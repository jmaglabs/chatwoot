class SuperAdmin::AppConfigsController < SuperAdmin::ApplicationController
  include WhatsappWebhookTokenCheck

  GENERAL_CONFIGS = %w[ENABLE_ACCOUNT_SIGNUP FIREBASE_PROJECT_ID FIREBASE_CREDENTIALS WEBHOOK_TIMEOUT MAXIMUM_FILE_UPLOAD_SIZE
                       WIDGET_TOKEN_EXPIRY MOBILE_APP_MIN_IOS_VERSION MOBILE_APP_MIN_ANDROID_VERSION].freeze
  META_INCIDENT_CONFIGS = %w[DISABLE_META_INBOX_CREATION DISABLE_META_MESSAGE_SENDING].freeze
  INSTAGRAM_CONFIGS = %w[
    INSTAGRAM_LOGIN_METHOD INSTAGRAM_APP_NAME INSTAGRAM_APP_ID INSTAGRAM_APP_SECRET
    INSTAGRAM_UNIFIED_APP_NAME INSTAGRAM_UNIFIED_APP_ID INSTAGRAM_UNIFIED_APP_SECRET INSTAGRAM_CONFIGURATION_ID
    INSTAGRAM_VERIFY_TOKEN INSTAGRAM_API_VERSION ENABLE_INSTAGRAM_CHANNEL_HUMAN_AGENT
  ].freeze
  SHOPIFY_CONFIGS = %w[
    ENABLE_SHOPIFY_INTEGRATION
    SHOPIFY_CLIENT_ID
    SHOPIFY_CLIENT_SECRET
    SHOPIFY_APP_STORE_URL
    SHOPIFY_PARTNER_ORGANIZATION_ID
    SHOPIFY_PARTNER_APP_ID
    SHOPIFY_PARTNER_ACCESS_TOKEN
    SHOPIFY_PARTNER_API_VERSION
  ].freeze
  # Nome, logos e links da instalação (marca própria). Logos e links aceitam caminho local ("/...") ou http(s).
  BRANDING_CONFIGS = %w[INSTALLATION_NAME BRAND_NAME LOGO LOGO_DARK LOGO_THUMBNAIL BRAND_URL WIDGET_BRAND_URL
                        TERMS_URL PRIVACY_URL DISPLAY_MANIFEST].freeze
  BRANDING_ASSET_CONFIGS = %w[LOGO LOGO_DARK LOGO_THUMBNAIL].freeze
  BRANDING_LINK_CONFIGS = %w[BRAND_URL WIDGET_BRAND_URL TERMS_URL PRIVACY_URL].freeze
  # Pages whose *_API_KEY values are never sent back to the browser; a blank field keeps the saved key.
  MASKED_KEY_CONFIGS = %w[captain waha].freeze

  before_action :set_config
  before_action :allowed_configs
  before_action :validate_config_payload, only: [:create, :test_waha]
  def show
    # ref: https://github.com/rubocop/rubocop/issues/7767
    # rubocop:disable Style/HashTransformValues
    @app_config = InstallationConfig.where(name: @allowed_configs)
                                    .pluck(:name, :serialized_value)
                                    .map { |name, serialized_value| [name, serialized_value['value']] }
                                    .to_h
    # rubocop:enable Style/HashTransformValues
    prepare_captain_fields if @config == 'captain'
    mask_saved_api_keys if MASKED_KEY_CONFIGS.include?(@config)
    @app_config['INSTAGRAM_LOGIN_METHOD'] = Instagram::LoginConfiguration.login_method if @config == 'instagram'
    @installation_configs = ConfigLoader.new.general_configs.each_with_object({}) do |config_hash, result|
      result[config_hash['name']] = config_hash.except('name')
    end
  end

  def create
    errors = shopify_partner_config_errors + stripe_config_errors + triage_provider_config_errors + branding_config_errors +
             whatsapp_webhook_token_errors
    editable_values.each do |key, value|
      break if errors.any?

      i = InstallationConfig.where(name: key).first_or_create(value: value, locked: false)
      i.value = value
      errors.concat(i.errors.full_messages) unless i.save
    end

    redirect_to super_admin_app_config_path(config: @config), flash: errors.any? ? { alert: errors.join(', ') } : success_flash
  end

  # Checks the WAHA URL and key typed on the page (or the saved key when the field is blank) without saving them.
  def test_waha
    values = params.fetch(:app_config, ActionController::Parameters.new).permit(*Whatsapp::Waha::Config::KEYS)
    api_key = values['WAHA_API_KEY'].presence || Whatsapp::Waha::Config.api_key
    version = Whatsapp::Waha::Client.new(base_url: values['WAHA_API_URL'], api_key: api_key).server_version
    details = version.is_a?(Hash) ? [version['version'], version['engine'], version['tier']].compact_blank.join(' · ') : ''
    redirect_with_waha_test_result(:notice, 'test_success', details: details.presence || '-')
  rescue Whatsapp::Waha::Client::Error => e
    redirect_with_waha_test_result(:alert, 'test_failure', error: e.message)
  end

  private

  # The flash partial renders HTML, and these texts come from the tested server: escape them.
  def redirect_with_waha_test_result(type, key, **texts)
    message = t("super_admin.waha.#{key}", **texts.transform_values { |text| ERB::Util.html_escape(text) })
    redirect_to super_admin_app_config_path(config: 'waha'), flash: { type => message }
  end

  def validate_config_payload
    return if params[:app_config].nil? || params[:app_config].is_a?(ActionController::Parameters)

    head :unprocessable_content
  end

  def prepare_captain_fields
    @app_config[SupportTriage::Provider::SELECTOR] ||= 'openai'
  end

  def mask_saved_api_keys
    @saved_secret_keys = @app_config.keys.select { |key| key.end_with?('_API_KEY') && @app_config[key].present? }
    @saved_secret_keys.each { |key| @app_config.delete(key) }
  end

  def editable_values
    values = params.fetch(:app_config, ActionController::Parameters.new).permit(*@allowed_configs)
    return values unless MASKED_KEY_CONFIGS.include?(@config)

    values.reject { |key, value| key.end_with?('_API_KEY') && value.blank? }
  end

  def triage_provider_config_errors
    return [] unless @config == 'captain'

    values = params.fetch(:app_config, ActionController::Parameters.new).permit(*SupportTriage::Provider::SETTINGS)
    provider = values[SupportTriage::Provider::SELECTOR]
    return [t('super_admin.triage_provider.invalid_provider')] if provider && !SupportTriage::Provider::PROVIDERS.key?(provider)

    invalid_model = SupportTriage::Provider::PROVIDERS.each_value.any? do |_key, name|
      values[name].present? && !SupportTriage::Provider::MODEL_FORMAT.match?(values[name])
    end
    errors = invalid_model ? [t('super_admin.triage_provider.invalid_model')] : []
    errors + crm_ai_pricing_errors
  end

  def crm_ai_pricing_errors
    raw = params.fetch(:app_config, ActionController::Parameters.new)[Crm::Ai::Pricing::CONFIG_KEY]
    return [] if raw.blank?

    JSON.parse(raw.to_s).is_a?(Hash) ? [] : [t('super_admin.triage_provider.invalid_pricing')]
  rescue JSON::ParserError
    [t('super_admin.triage_provider.invalid_pricing')]
  end

  def branding_config_errors
    return [] unless @config == 'branding'

    values = params.fetch(:app_config, ActionController::Parameters.new).permit(*BRANDING_CONFIGS)
    errors = []
    errors << t('super_admin.branding.errors.installation_name') if values.key?('INSTALLATION_NAME') && values['INSTALLATION_NAME'].blank?
    invalid = (BRANDING_ASSET_CONFIGS + BRANDING_LINK_CONFIGS).select do |key|
      values[key].present? && !valid_branding_url?(values[key], allow_path: BRANDING_ASSET_CONFIGS.include?(key))
    end
    errors << t('super_admin.branding.errors.invalid_url', fields: invalid.join(', ')) if invalid.any?
    errors
  end

  def valid_branding_url?(value, allow_path:)
    value = value.to_s.strip
    return true if allow_path && value.start_with?('/') && !value.start_with?('//')

    uri = URI.parse(value)
    uri.is_a?(URI::HTTP) && uri.host.present?
  rescue URI::InvalidURIError
    false
  end

  def stripe_config_errors
    return [] unless @config == 'stripe'

    values = InstallationConfig.where(name: @allowed_configs).to_h { |config| [config.name, config.value] }
    values.merge!(params.fetch('app_config', {}).permit(*@allowed_configs).to_h)
    Integrations::Stripe::Oauth.configuration_errors(url: values['STRIPE_APP_AUTHORIZE_URL'], key: values['STRIPE_APP_SECRET_KEY'])
  end

  def set_config
    @config = action_name == 'test_waha' ? 'waha' : (params[:config] || 'general')
  end

  def allowed_configs
    general_configs = GENERAL_CONFIGS + (ChatwootApp.chatwoot_cloud? ? META_INCIDENT_CONFIGS : [])

    mapping = {
      'facebook' => %w[FB_APP_ID FB_VERIFY_TOKEN FB_APP_SECRET IG_VERIFY_TOKEN FACEBOOK_API_VERSION ENABLE_MESSENGER_CHANNEL_HUMAN_AGENT],
      'shopify' => SHOPIFY_CONFIGS,
      'microsoft' => %w[AZURE_APP_ID AZURE_APP_SECRET],
      'email' => %w[MAILER_INBOUND_EMAIL_DOMAIN ACCOUNT_EMAILS_LIMIT ACCOUNT_EMAILS_PLAN_LIMITS],
      'linear' => %w[LINEAR_CLIENT_ID LINEAR_CLIENT_SECRET],
      'stripe' => %w[STRIPE_APP_AUTHORIZE_URL STRIPE_APP_SECRET_KEY STRIPE_APP_WEBHOOK_SECRET],
      'slack' => %w[SLACK_CLIENT_ID SLACK_CLIENT_SECRET SLACK_SIGNING_SECRET],
      'instagram' => INSTAGRAM_CONFIGS,
      'tiktok' => %w[TIKTOK_APP_ID TIKTOK_APP_SECRET TIKTOK_API_VERSION],
      'waha' => Whatsapp::Waha::Config::KEYS,
      'whatsapp_embedded' => WHATSAPP_EMBEDDED_CONFIGS,
      'notion' => %w[NOTION_CLIENT_ID NOTION_CLIENT_SECRET],
      'google' => %w[GOOGLE_OAUTH_CLIENT_ID GOOGLE_OAUTH_CLIENT_SECRET GOOGLE_OAUTH_REDIRECT_URI ENABLE_GOOGLE_OAUTH_LOGIN],
      'captain' => captain_configs,
      'branding' => BRANDING_CONFIGS
    }

    @allowed_configs = mapping.fetch(@config, general_configs)
  end

  def captain_configs
    SupportTriage::Provider::SETTINGS +
      %w[CAPTAIN_OPEN_AI_ENDPOINT CAPTAIN_OPENROUTER_API_KEY CAPTAIN_OPENROUTER_DECISION_MODEL_ENDPOINT] +
      [Crm::Ai::Pricing::CONFIG_KEY]
  end

  def shopify_partner_config_errors
    return [] unless @config == 'shopify'

    saved_values = InstallationConfig.where(name: Shopify::PartnerConfiguration::KEYS).each_with_object({}) do |config, values|
      values[config.name] = config.value
    end
    submitted_values = params.fetch('app_config', {}).permit(*SHOPIFY_CONFIGS).to_h
    Shopify::PartnerConfiguration.validate_for_save!(saved_values.merge(submitted_values))
    []
  rescue Shopify::PartnerClient::ConfigurationError => e
    [e.message]
  end

  def success_notice
    message = t('super_admin.app_configs.saved')
    return message unless restart_required_config_saved?

    "#{message.delete_suffix('.')}. #{t('super_admin.app_configs.restart_required')}"
  end

  def success_flash
    restart_required_config_saved? ? { success: success_notice } : { notice: success_notice }
  end

  def restart_required_config_saved?
    params.fetch('app_config', {}).keys.intersect?(InstallationConfig::RESTART_REQUIRED_CONFIG_KEYS)
  end
end
