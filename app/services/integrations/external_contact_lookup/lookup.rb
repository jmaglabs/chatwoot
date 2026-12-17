# Asks the account's external system who the contact is. Read only: the contact is never
# changed and nothing is saved in the database. The only copy of the answer is a 5 minute
# Redis cache per account and contact, whose key changes when the integration settings or
# the contact's phone, e-mail or identifier change. Errors are never cached.
class Integrations::ExternalContactLookup::Lookup
  APP_ID = 'external_contact_lookup'.freeze
  CACHE_TTL = 5.minutes
  CACHE_PREFIX = 'external_contact_lookup'.freeze
  E164 = /\A\+[1-9]\d{6,14}\z/
  OUTCOME_DEFAULTS = { data: nil, looked_up_at: nil, cached: false, error_code: nil, http_status: nil, warnings: [] }.freeze

  Outcome = Data.define(:status, :data, :looked_up_at, :cached, :error_code, :http_status, :warnings) do
    def initialize(**attrs)
      super(**OUTCOME_DEFAULTS, **attrs)
    end

    def as_json(*)
      {
        status: status, data: data, looked_up_at: looked_up_at, cached: cached,
        error_code: error_code, http_status: http_status, warnings: warnings
      }.compact
    end
  end

  def self.query_params_for(contact)
    {
      phone: (contact.phone_number if contact.phone_number.to_s.match?(E164)),
      email: contact.email.presence,
      identifier: contact.identifier.presence
    }.compact
  end

  def initialize(hook:, contact:)
    @hook = hook
    @contact = contact
  end

  def perform(refresh: false)
    params = self.class.query_params_for(@contact)
    return Outcome.new(status: 'no_data') if params.empty?

    unless refresh
      cached = read_cache(params)
      return cached if cached
    end

    outcome = self.class.fetch(@hook, params)
    write_cache(params, outcome) if %w[found not_found].include?(outcome.status)
    outcome
  end

  # One request to the endpoint, without cache. Also used by "Test connection".
  def self.fetch(hook, params)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    response = Integrations::ExternalContactLookup::Client.new(endpoint_url: hook.settings['endpoint_url'],
                                                               token: hook.access_token).get(params)
    result = Integrations::ExternalContactLookup::ResponseParser.parse(response.body)
    Outcome.new(status: result.payload[:found] ? 'found' : 'not_found', data: result.payload,
                looked_up_at: Time.current.iso8601, warnings: result.warnings)
  rescue Integrations::ExternalContactLookup::Client::Error, Integrations::ExternalContactLookup::ResponseParser::ContractError => e
    log_failure(hook, e, started)
    failure_outcome(e)
  end

  def self.failure_outcome(error)
    case error
    when Integrations::ExternalContactLookup::ResponseParser::ContractError
      Outcome.new(status: 'error', error_code: "contract_#{error.code}", looked_up_at: Time.current.iso8601)
    when Integrations::ExternalContactLookup::Client::HttpStatusError
      Outcome.new(status: 'error', error_code: 'http_status', http_status: error.status, looked_up_at: Time.current.iso8601)
    else
      Outcome.new(status: 'error', error_code: error.code, looked_up_at: Time.current.iso8601)
    end
  end

  # Only the error class, the account and the time go to the log: no URL, token or contact data.
  def self.log_failure(hook, error, started)
    elapsed = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round if started
    Rails.logger.warn({ event: 'external_contact_lookup.failed', account_id: hook.account_id,
                        error: error.class.name.demodulize, duration_ms: elapsed }.compact.to_json)
  end

  def self.config_version(hook)
    Digest::SHA256.hexdigest([hook.id, hook.updated_at.to_f, hook.settings.to_json].join('|'))
  end

  private

  def cache_key(params)
    fingerprint = Digest::SHA256.hexdigest([self.class.config_version(@hook), params.sort.to_json].join('|'))
    "#{CACHE_PREFIX}:#{@hook.account_id}:#{@contact.id}:#{fingerprint}"
  end

  def read_cache(params)
    raw = Redis::Alfred.get(cache_key(params))
    return if raw.blank?

    cached = JSON.parse(raw)
    Outcome.new(status: cached['status'], data: cached['data'], looked_up_at: cached['looked_up_at'], cached: true)
  rescue JSON::ParserError
    nil
  end

  def write_cache(params, outcome)
    value = { status: outcome.status, data: outcome.data, looked_up_at: outcome.looked_up_at }.to_json
    Redis::Alfred.set(cache_key(params), value, ex: CACHE_TTL.to_i)
  end
end
