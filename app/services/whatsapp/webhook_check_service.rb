# "Verificar webhook" of a WhatsApp Cloud inbox (Settings › Inbox › Conexão e segurança), JMAG Labs fork.
#
# perform(live: false) only reads what this server saw: the last webhook Meta delivered and the last one refused
# (Whatsapp::WebhookActivity). perform(live: true) also asks Meta, read only, without sending any message:
# - callback: where Meta sends the events of this number (number, WhatsApp account or app address);
# - waba_subscription: whether an app is subscribed to the WhatsApp account (subscribed_apps);
# - app_secret / app_fields: with the app token (app id + the inbox app secret), the fields of the app webhook.
#   Meta refusing that token means the app secret saved in the inbox is not the one of the app.
#
# Each check has a status: ok, warning, error or unknown (Meta did not answer). No token or secret is returned.
class Whatsapp::WebhookCheckService
  RECENT = 24.hours
  # A refusal older than this no longer makes the state "error" on its own.
  FAILURE_WINDOW = 7.days
  REQUIRED_FIELDS = %w[messages].freeze
  # Meta codes for an app token that does not match the app (wrong secret).
  APP_TOKEN_ERROR_CODES = [100, 101, 102, 190].freeze

  def initialize(channel)
    @channel = channel
    @api_client = Whatsapp::FacebookApiClient.new(provider_config['api_key'])
  end

  def perform(live: false)
    activity = Whatsapp::WebhookActivity.new(@channel).read
    checks = live ? live_checks : []
    {
      state: state(activity, checks),
      checked_at: live ? Time.current.iso8601 : nil,
      callback_url: @channel.webhook_url,
      last_event: activity[:last_event],
      last_failure: activity[:last_failure],
      checks: checks
    }
  end

  private

  def live_checks
    [callback_check, subscription_check, *app_checks]
  end

  def state(activity, checks)
    return 'error' if checks.any? { |check| check[:status] == 'error' } || recent_failure?(activity)
    return 'working' if recent?(activity[:last_event], RECENT)

    'no_recent_events'
  end

  # A refusal counts while it is newer than the last accepted webhook.
  def recent_failure?(activity)
    failure = activity[:last_failure]
    return false unless recent?(failure, FAILURE_WINDOW)

    event = activity[:last_event]
    event.blank? || parse_time(failure[:at]) > parse_time(event[:at])
  end

  def recent?(entry, window)
    time = parse_time(entry&.dig(:at))
    time.present? && time > window.ago
  end

  def parse_time(value)
    Time.zone.parse(value.to_s)
  rescue ArgumentError
    nil
  end

  def callback_check
    configuration = @api_client.fetch_phone_number(provider_config['phone_number_id'], fields: 'webhook_configuration')
                               .fetch('webhook_configuration', {}) || {}
    level, url = effective_callback(configuration)
    return check(:callback, 'error', reason: 'not_configured') if url.blank?
    return check(:callback, 'ok', level: level, url: url) if @channel.accepted_webhook_urls.include?(url)

    check(:callback, 'error', reason: 'other_address', level: level, url: url)
  rescue StandardError => e
    meta_failure(:callback, e)
  end

  # The number address wins over the WhatsApp account one, which wins over the app one.
  def effective_callback(configuration)
    { 'phone_number' => %w[override_callback_uri phone_number], 'whatsapp_business_account' => %w[whatsapp_business_account],
      'application' => %w[application] }.each do |level, keys|
      url = keys.filter_map { |key| configuration[key].presence }.first
      return [level, url] if url
    end
    [nil, nil]
  end

  def subscription_check
    apps = @api_client.fetch_subscribed_apps(provider_config['business_account_id']).fetch('data', [])
    names = apps.filter_map { |app| app.dig('whatsapp_business_api_data', 'name').presence }
    return check(:waba_subscription, 'error', reason: 'not_subscribed') if apps.empty?

    check(:waba_subscription, 'ok', apps: names.first(5))
  rescue StandardError => e
    meta_failure(:waba_subscription, e)
  end

  def app_checks
    app_id = token_app_id
    return [check(:app_secret, 'unknown', reason: 'app_unknown'), check(:app_fields, 'unknown', reason: 'app_unknown')] if app_id.blank?

    secret = app_secret
    return [check(:app_secret, 'warning', reason: 'missing'), check(:app_fields, 'unknown', reason: 'secret_missing')] if secret.blank?

    subscriptions = @api_client.fetch_app_subscriptions(app_id, secret).fetch('data', [])
    [check(:app_secret, 'ok'), app_fields_check(subscriptions)]
  rescue StandardError => e
    return [check(:app_secret, 'error', reason: 'mismatch'), check(:app_fields, 'unknown', reason: 'secret_mismatch')] if app_token_refused?(e)

    [meta_failure(:app_secret, e), check(:app_fields, 'unknown', reason: 'meta_error')]
  end

  def app_fields_check(subscriptions)
    subscription = subscriptions.find { |item| item['object'] == 'whatsapp_business_account' }
    return check(:app_fields, 'error', reason: 'no_webhook', missing: REQUIRED_FIELDS) if subscription.blank?

    fields = Array(subscription['fields']).filter_map { |field| field.is_a?(Hash) ? field['name'] : field }.uniq
    missing = REQUIRED_FIELDS - fields
    details = { fields: fields.first(30), callback_url: subscription['callback_url'], active: subscription['active'] != false }
    return check(:app_fields, 'error', reason: 'missing_fields', missing: missing, **details) if missing.any?

    check(:app_fields, 'ok', **details)
  end

  def token_app_id
    @api_client.fetch_token_app['id'].presence
  rescue StandardError
    nil
  end

  # Embedded signup inboxes use the app of this installation; manual ones the secret typed by the customer.
  def app_secret
    return GlobalConfigService.load('WHATSAPP_APP_SECRET', nil).presence if provider_config['source'] == 'embedded_signup'

    provider_config['app_secret'].presence
  end

  def app_token_refused?(error)
    APP_TOKEN_ERROR_CODES.include?(meta_error(error)&.dig('code'))
  end

  def meta_failure(key, error)
    message = meta_error(error)&.dig('message').to_s.truncate(200)
    check(key, 'unknown', reason: 'meta_error', message: message.presence)
  end

  # Only the error Meta returned in the body; the raw exception may carry the request address.
  def meta_error(error)
    body = error.message.to_s[/\{.*\}/m]
    body && JSON.parse(body)['error']
  rescue JSON::ParserError
    nil
  end

  def check(key, status, **details)
    { key: key.to_s, status: status, **details.compact }
  end

  def provider_config
    @channel.provider_config.to_h
  end
end
