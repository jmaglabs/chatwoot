# "Verificar webhook" of a WhatsApp Cloud inbox (Settings › Inbox › Conexão e segurança), JMAG Labs fork.
#
# perform(live: false) only reads what this server saw: the last webhook Meta delivered and the last one refused
# (Whatsapp::WebhookActivity). perform(live: true) also asks Meta, read only, without sending any message:
# - callback: where Meta sends the events of this number (number, WhatsApp account or app address);
# - waba_subscription: which apps are subscribed to the WhatsApp account (subscribed_apps), which one points to
#   this server and whether the App ID of the inbox is one of them;
# - app_secret: whether the secret saved in the inbox belongs to the App ID (app token); when not, which subscribed
#   app it belongs to;
# - app_fields: with the app token, the webhook address and the fields of that app.
#
# Each check has a status: ok, warning, error or unknown (Meta did not answer). No token or secret is returned.
class Whatsapp::WebhookCheckService
  RECENT = 24.hours
  # A refusal older than this no longer makes the state "error" on its own.
  FAILURE_WINDOW = 7.days
  REQUIRED_FIELDS = %w[messages].freeze
  MAX_APPS = 10

  def initialize(channel)
    @channel = channel
    @api_client = Whatsapp::FacebookApiClient.new(provider_config['api_key'])
    @identity = Whatsapp::MetaAppIdentity.new(channel, api_client: @api_client)
  end

  def perform(live: false)
    @activity = Whatsapp::WebhookActivity.new(@channel).read
    checks = live ? live_checks : []
    result = {
      state: state(@activity, checks),
      checked_at: live ? Time.current.iso8601 : nil,
      callback_url: @channel.webhook_url,
      last_event: @activity[:last_event],
      last_failure: @activity[:last_failure],
      checks: checks
    }
    live ? result.merge(app: @app.compact) : result
  end

  private

  def live_checks
    @app = @identity.current
    @secret = @identity.app_secret
    @secret_result = @identity.secret_check(@app[:id], @secret) if @app[:id] && @secret
    @app[:name] ||= @secret_result&.dig(:name)
    @subscription = load_subscription
    [callback_check, subscription_check, app_secret_check, app_fields_check]
  end

  def secret_ok?
    @secret_result&.dig(:matches) == true
  end

  # The app webhook (object whatsapp_business_account) of the App ID, only readable with its secret.
  def load_subscription
    return unless secret_ok?

    data = @api_client.fetch_app_subscriptions(@app[:id], @secret).fetch('data', [])
    data.find { |item| item['object'] == 'whatsapp_business_account' } || {}
  rescue StandardError => e
    e
  end

  def subscribed_apps
    @subscribed_apps ||= @identity.subscribed_apps
  end

  def ours?(url)
    url.present? && @channel.accepted_webhook_urls.include?(url)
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
    return callback_without_address if url.blank?
    return check(:callback, 'ok', level: level, url: url) if @channel.accepted_webhook_urls.include?(url)

    check(:callback, 'error', reason: 'other_address', level: level, url: url)
  rescue StandardError => e
    meta_failure(:callback, e)
  end

  # The token shows no address, yet the app webhook of the App ID or another subscribed app may point here.
  def callback_without_address
    return check(:callback, 'ok', level: 'application', url: @subscription['callback_url']) if subscription_points_here?

    pointing = apps_pointing_here
    return check(:callback, 'ok', level: 'whatsapp_business_account', url: @channel.webhook_url) if pointing.any?
    return check(:callback, 'warning', reason: 'other_app') if events_arrive?

    check(:callback, 'error', reason: 'not_configured')
  end

  def subscription_points_here?
    @subscription.is_a?(Hash) && ours?(@subscription['callback_url'])
  end

  def apps_pointing_here
    subscribed_apps.select { |app| ours?(app[:override_url]) }
  rescue StandardError
    []
  end

  # Meta reached this server lately, accepted or refused: some app points here.
  def events_arrive?
    [@activity[:last_event], @activity[:last_failure]].any? { |entry| recent?(entry, FAILURE_WINDOW) }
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
    apps = subscribed_apps
    return check(:waba_subscription, 'error', reason: 'not_subscribed') if apps.empty?

    listed = apps.first(MAX_APPS).map { |app| app_entry(app) }
    details = subscription_details(listed)
    return check(:waba_subscription, 'warning', reason: 'app_not_subscribed', **details) if saved_app_missing?(listed)

    check(:waba_subscription, 'ok', **details)
  rescue StandardError => e
    meta_failure(:waba_subscription, e)
  end

  def subscription_details(listed)
    pointing = listed.select { |app| app[:points_here] == true }.pluck(:name).compact
    { apps: listed, pointing: pointing.presence, app_id: @app[:id], app_name: @app[:name] }
  end

  def saved_app_missing?(listed)
    @app[:id].present? && listed.none? { |app| app[:saved] }
  end

  # points_here: true or false when known (app webhook read with the secret, or a WhatsApp account override), nil otherwise.
  def app_entry(app)
    saved = app[:id].present? && app[:id] == @app[:id]
    points = if app[:override_url].present? then ours?(app[:override_url])
             elsif saved && @subscription.is_a?(Hash) then ours?(@subscription['callback_url'])
             end
    { id: app[:id], name: app[:name], saved: saved, points_here: points }
  end

  def app_secret_check
    return check(:app_secret, 'unknown', reason: 'app_unknown') if @app[:id].blank?
    return check(:app_secret, 'warning', reason: 'missing', **app_details) if @secret.blank?
    return check(:app_secret, 'ok', **app_details) if secret_ok?
    return check(:app_secret, 'unknown', reason: 'meta_error') if @secret_result[:matches].nil?

    check(:app_secret, 'error', reason: 'mismatch', owner: secret_owner, **app_details)
  end

  def secret_owner
    return if @identity.embedded?

    @identity.secret_owner(@secret, subscribed_apps, except: @app[:id])
  rescue StandardError
    nil
  end

  def app_details
    { app_id: @app[:id], app_name: @app[:name], app_source: @app[:source] }
  end

  def app_fields_check
    return check(:app_fields, 'unknown', reason: 'app_unknown') if @app[:id].blank?
    return check(:app_fields, 'unknown', reason: 'secret_missing') if @secret.blank?
    return check(:app_fields, 'unknown', reason: secret_ok? ? 'meta_error' : 'secret_mismatch') if @subscription.nil?
    return meta_failure(:app_fields, @subscription) if @subscription.is_a?(StandardError)

    subscription_fields_check(@subscription)
  end

  def subscription_fields_check(subscription)
    return check(:app_fields, 'error', reason: 'no_webhook', missing: REQUIRED_FIELDS, app_name: @app[:name]) if subscription.blank?

    fields = Array(subscription['fields']).filter_map { |field| field.is_a?(Hash) ? field['name'] : field }.uniq
    missing = REQUIRED_FIELDS - fields
    details = { fields: fields.first(30), url: subscription['callback_url'], active: subscription['active'] != false,
                app_name: @app[:name] }
    return check(:app_fields, 'error', reason: 'other_address', **details) unless ours?(subscription['callback_url'])
    return check(:app_fields, 'error', reason: 'missing_fields', missing: missing, **details) if missing.any?

    check(:app_fields, 'ok', **details)
  end

  def meta_failure(key, error)
    message = meta_error(error)&.dig('message').to_s.truncate(200)
    check(key, 'unknown', reason: 'meta_error', message: message.presence)
  end

  def meta_error(error)
    Whatsapp::MetaAppIdentity.meta_error(error)
  end

  def check(key, status, **details)
    { key: key.to_s, status: status, **details.compact }
  end

  def provider_config
    @channel.provider_config.to_h
  end
end
