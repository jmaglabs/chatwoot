# Checks the account token with Meta (GET /me/permissions) and records the
# result on the connection: ok, invalid (expired or revoked), missing_permission
# (lacks a WhatsApp permission the CAPI needs) or error (Meta could not answer).
# The permission to read ads (`ads_read`) is recorded apart (ads_permission):
# the CAPI works without it.
# Reads only; never sends an event.
class MetaCapi::TokenCheck
  REQUIRED_PERMISSIONS = %w[whatsapp_business_management whatsapp_business_manage_events].freeze
  ADS_PERMISSION = 'ads_read'.freeze

  Outcome = Struct.new(:status, :missing, :message, keyword_init: true)

  # Permissions granted in an answer of GET /me/permissions.
  def self.granted(body)
    Array(body['data']).filter_map { |item| item['permission'] if item.is_a?(Hash) && item['status'] == 'granted' }
  end

  def initialize(connection)
    @connection = connection
  end

  def perform
    return record(Outcome.new(status: 'missing', missing: [], message: nil)) unless @connection.token_configured?

    result = MetaCapi::Client.new(@connection.access_token).get('/me/permissions')
    @connection.ads_permission = self.class.granted(result.body).include?(ADS_PERMISSION) ? 'ok' : 'missing' if result.ok
    record(outcome_for(result))
  end

  private

  def outcome_for(result)
    return Outcome.new(status: 'invalid', missing: [], message: result.error_message) if result.token_refused?
    return Outcome.new(status: 'error', missing: [], message: result.error_message || "HTTP #{result.status}") unless result.ok

    missing = REQUIRED_PERMISSIONS - self.class.granted(result.body)
    return Outcome.new(status: 'ok', missing: [], message: nil) if missing.empty?

    Outcome.new(status: 'missing_permission', missing: missing, message: missing.join(', '))
  end

  def record(outcome)
    if @connection.persisted?
      @connection.record_token_check(status: outcome.status, error: outcome.message)
      MetaCapi::Alert.resolve(@connection, ['token_invalid']) if outcome.status == 'ok'
    end
    outcome
  end
end
