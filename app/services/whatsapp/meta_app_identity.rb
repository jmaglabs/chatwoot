# The Meta app (App ID) behind a WhatsApp Cloud inbox (JMAG Labs fork). Settings › Inbox › Conexão e segurança.
#
# - Embedded signup inboxes use the app of this installation (Super Admin), never edited per inbox.
# - Manual inboxes keep the App ID typed (or confirmed) by the administrator in provider_config['meta_app_id'];
#   until then it is read from the token of the inbox (GET /app), without saving anything.
# - The app secret is confirmed with the app token (app id + secret): Meta only answers when the pair matches.
#
# Every Meta call here is read only. Secrets are never returned or logged.
class Whatsapp::MetaAppIdentity
  APP_ID_FORMAT = /\A\d{1,25}\z/
  # Meta codes for an app token that does not match the app (wrong secret or wrong app id).
  REFUSED_CODES = [100, 101, 102, 190].freeze
  # How many other apps of the WhatsApp account are tried to tell who a wrong secret belongs to.
  OWNER_CANDIDATES = 5

  def self.valid_app_id?(value)
    value.to_s.match?(APP_ID_FORMAT)
  end

  # Only the error Meta returned in the body; the raw exception may carry the request address.
  def self.meta_error(error)
    body = error.message.to_s[/\{.*\}/m]
    body && JSON.parse(body)['error']
  rescue JSON::ParserError
    nil
  end

  def initialize(channel, api_client: nil)
    @channel = channel
    @api_client = api_client || Whatsapp::FacebookApiClient.new(provider_config['api_key'])
  end

  def embedded?
    provider_config['source'] == 'embedded_signup'
  end

  # { id:, name:, source: } with source installation, saved or token (nil when unknown).
  def current
    return installation_app if embedded?

    saved = provider_config['meta_app_id'].presence
    return { id: saved, name: provider_config['meta_app_name'].presence, source: 'saved' } if saved

    token_app
  end

  def token_app
    app = @api_client.fetch_token_app
    id = app['id'].to_s
    return blank_app unless self.class.valid_app_id?(id)

    { id: id, name: app['name'].presence, source: 'token' }
  rescue StandardError
    blank_app
  end

  # Embedded signup inboxes use the app of this installation; manual ones the secret typed by the customer.
  def app_secret
    return GlobalConfigService.load('WHATSAPP_APP_SECRET', nil).presence if embedded?

    provider_config['app_secret'].presence
  end

  # { matches: true | false | nil, name: } — nil when Meta did not answer.
  def secret_check(app_id, secret)
    return { matches: nil } if app_id.blank? || secret.blank?

    app = @api_client.fetch_app_with_secret(app_id, secret)
    { matches: app['id'].to_s == app_id.to_s, name: app['name'].presence }
  rescue StandardError => e
    { matches: refused?(e) ? false : nil }
  end

  # The app of the WhatsApp account this secret belongs to, among the subscribed ones ({ id:, name: } or nil).
  def secret_owner(secret, apps, except: nil)
    return if secret.blank?

    candidates = apps.select { |app| app[:id].present? && app[:id] != except.to_s }.first(OWNER_CANDIDATES)
    owner = candidates.find { |app| secret_check(app[:id], secret)[:matches] == true }
    owner&.slice(:id, :name)
  end

  # Apps subscribed to the WhatsApp account: [{ id:, name:, override_url: }]. Raises when Meta refuses.
  def subscribed_apps
    @subscribed_apps ||= @api_client.fetch_subscribed_apps(provider_config['business_account_id']).fetch('data', []).filter_map do |item|
      data = item['whatsapp_business_api_data'] || {}
      next if data['id'].blank? && data['name'].blank?

      { id: data['id'].to_s.presence, name: data['name'].presence, override_url: item['override_callback_uri'].presence }
    end
  end

  # Name of an app from the WhatsApp account subscriptions, when Meta tells it.
  def app_name(app_id)
    subscribed_apps.find { |app| app[:id] == app_id.to_s }&.dig(:name)
  rescue StandardError
    nil
  end

  private

  def installation_app
    id = GlobalConfigService.load('WHATSAPP_APP_ID', nil).to_s
    return blank_app unless self.class.valid_app_id?(id)

    { id: id, name: app_name(id), source: 'installation' }
  end

  def blank_app
    { id: nil, name: nil, source: nil }
  end

  def refused?(error)
    REFUSED_CODES.include?(self.class.meta_error(error)&.dig('code'))
  end

  def provider_config
    @channel.provider_config.to_h
  end
end
