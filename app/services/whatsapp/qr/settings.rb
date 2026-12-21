# Installation wide settings of one QR provider, kept in Super Admin > Settings > WhatsApp > <provider>:
# on/off, the server URL and the key (Evolution global API key, Uazapi admin token or Z-API account
# security token). The key is stored encrypted and only its last 4 characters are ever shown again.
class Whatsapp::Qr::Settings
  include ActiveModel::Model

  DEFAULT_URLS = { 'zapi' => 'https://api.z-api.io' }.freeze
  MAX_KEY_LENGTH = 512

  attr_accessor :provider, :enabled, :api_url, :encrypted_api_key, :api_key_hint
  attr_writer :api_key

  validate :url_valid, if: :enabled?
  validate :key_present, if: :enabled?
  validate :key_format
  validate :key_storable

  class << self
    def config_name(provider)
      "WHATSAPP_QR_#{provider.to_s.upcase}"
    end

    def for(provider)
      stored = InstallationConfig.find_by(name: config_name(provider))&.value
      stored = stored.is_a?(Hash) ? stored.stringify_keys : {}
      new(provider: provider.to_s, enabled: stored['enabled'] == true, api_url: stored['api_url'].presence || DEFAULT_URLS[provider.to_s],
          encrypted_api_key: stored['encrypted_api_key'], api_key_hint: stored['api_key_hint'])
    end

    # A blank key keeps the saved one, but only for the same server: otherwise whoever edits the URL
    # could have the saved key sent somewhere else.
    def from_form(provider, params)
      params = params.to_h.stringify_keys
      saved = self.for(provider)
      settings = new(provider: provider.to_s, enabled: ActiveModel::Type::Boolean.new.cast(params['enabled']) == true,
                     api_url: normalize_url(params['api_url']).presence || DEFAULT_URLS[provider.to_s],
                     api_key: params['api_key'].to_s.strip.presence)
      settings.reuse_key_of(saved) if params['api_key'].to_s.strip.blank?
      settings
    end

    def normalize_url(value)
      value.to_s.strip.delete_suffix('/')
    end
  end

  def enabled?
    enabled == true
  end

  def api_key
    @api_key.presence || Whatsapp::Qr::Secret.decrypt(encrypted_api_key)
  end

  def api_key?
    @api_key.present? || encrypted_api_key.present?
  end

  def available?
    enabled? && api_url.present? && api_key?
  end

  def reuse_key_of(saved)
    return unless saved.api_key? && same_server?(saved.api_url, api_url)

    self.encrypted_api_key = saved.encrypted_api_key
    self.api_key_hint = saved.api_key_hint
  end

  def save
    return false unless valid?

    if @api_key.present?
      self.encrypted_api_key = Whatsapp::Qr::Secret.encrypt(@api_key)
      self.api_key_hint = Whatsapp::Qr::Secret.hint(@api_key)
    end
    config = InstallationConfig.find_or_initialize_by(name: self.class.config_name(provider))
    # Locked: the generic installation config editor must not list it.
    config.locked = true
    config.value = { 'enabled' => enabled?, 'api_url' => api_url, 'encrypted_api_key' => encrypted_api_key, 'api_key_hint' => api_key_hint }.compact
    config.save!
  end

  private

  def same_server?(first, second)
    origin(first).present? && origin(first) == origin(second)
  end

  def origin(value)
    uri = URI.parse(value.to_s)
    [uri.scheme, uri.host&.downcase, uri.port] if uri.host
  rescue URI::InvalidURIError
    nil
  end

  def url_valid
    uri = URI.parse(api_url.to_s)
    return if uri.is_a?(URI::HTTP) && uri.host.present? && uri.userinfo.blank?

    errors.add(:api_url, I18n.t('super_admin.whatsapp_qr.errors.url_invalid'))
  rescue URI::InvalidURIError
    errors.add(:api_url, I18n.t('super_admin.whatsapp_qr.errors.url_invalid'))
  end

  def key_present
    errors.add(:api_key, I18n.t('super_admin.whatsapp_qr.errors.key_required')) unless api_key?
  end

  def key_format
    return if @api_key.blank?
    return unless @api_key.length > MAX_KEY_LENGTH || @api_key.match?(/\s/)

    errors.add(:api_key, I18n.t('super_admin.whatsapp_qr.errors.key_invalid'))
  end

  def key_storable
    return if @api_key.blank? || Whatsapp::Qr::Secret.available?

    errors.add(:api_key, I18n.t('super_admin.whatsapp_qr.errors.encryption_unavailable'))
  end
end
