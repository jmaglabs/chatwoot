# == Schema Information
#
# Table name: channel_whatsapp
#
#  id                             :bigint           not null, primary key
#  business_management_token      :text
#  message_templates              :jsonb
#  message_templates_last_updated :datetime
#  phone_number                   :string           not null
#  phone_number_health            :jsonb            not null
#  phone_number_health_checked_at :datetime
#  phone_number_health_error      :string
#  provider                       :string           default("default")
#  provider_config                :jsonb
#  created_at                     :datetime         not null
#  updated_at                     :datetime         not null
#  account_id                     :integer          not null
#
# Indexes
#
#  index_channel_whatsapp_on_phone_number                    (phone_number) UNIQUE
#  index_channel_whatsapp_on_phone_number_health_checked_at  (phone_number_health_checked_at)
#

class Channel::Whatsapp < ApplicationRecord
  include Channelable
  include Reauthorizable
  include WhatsappMessagingAccount
  include WhatsappWahaSession
  include WhatsappQrSession
  include WhatsappVoiceCallSettings
  include WhatsappVoiceCallCaptureSettings
  include WhatsappMetaTokenStatus

  self.table_name = 'channel_whatsapp'
  EDITABLE_ATTRS = [:phone_number, :provider, { provider_config: {} }].freeze
  encrypts :business_management_token if Chatwoot.encryption_configured?

  # default at the moment is 360dialog lets change later.
  PROVIDERS = %w[default whatsapp_cloud waha evolution uazapi zapi].freeze
  # Super Admin setting: the verify token of the single webhook URL, the same for every number.
  GLOBAL_WEBHOOK_VERIFY_TOKEN_CONFIG = 'WHATSAPP_WEBHOOK_VERIFY_TOKEN'.freeze
  # Raised when Meta would be given the single URL while Super Admin has no verify token for it.
  class WebhookVerifyTokenMissing < StandardError; end
  # Secrets the inbox API does not send to the browser (see keep_saved_secrets).
  KEPT_SECRETS = %w[api_key app_secret].freeze

  before_validation :ensure_webhook_token
  before_validation :keep_saved_secrets, on: :update

  validates :provider, inclusion: { in: PROVIDERS }
  validates :phone_number, presence: true, uniqueness: true
  validate :validate_provider_config
  validate :validate_app_secret, if: :app_secret_required?

  after_create :sync_templates
  after_update_commit :log_credentials_transfer, if: :saved_change_to_provider_config?
  before_destroy :teardown_webhooks
  after_commit :setup_webhooks, on: :create, if: :should_auto_setup_webhooks?

  def name
    'Whatsapp'
  end

  def provider_service
    case provider
    when 'whatsapp_cloud'
      Whatsapp::Providers::WhatsappCloudService.new(whatsapp_channel: self)
    when 'waha'
      Whatsapp::Providers::WahaService.new(whatsapp_channel: self)
    when *Whatsapp::Qr::Providers::KEYS
      Whatsapp::Providers::QrService.new(whatsapp_channel: self)
    else
      Whatsapp::Providers::Whatsapp360DialogService.new(whatsapp_channel: self)
    end
  end

  def template_access_token
    return provider_config['api_key'] unless ChatwootApp.chatwoot_cloud? && provider_config['source'] == 'embedded_signup'

    business_management_token.presence || provider_config['api_key']
  end

  def serializable_hash(options = nil)
    super.except('business_management_token')
  end

  # Whether the pending (unsaved) provider_config change drops the embedded_signup
  # source marker, i.e. this save is an embedded signup → manual setup transfer.
  def embedded_to_manual_transfer_pending?
    before, after = provider_config_change
    before&.dig('source') == 'embedded_signup' && after['source'] != 'embedded_signup'
  end

  # WhatsApp Cloud inboxes share one callback URL; the inbox comes from the payload (JMAG Labs fork).
  def self.unified_webhook_url
    "#{ENV.fetch('FRONTEND_URL', nil)}/webhooks/whatsapp"
  end

  # Callback URL to give Meta: the single one for WhatsApp Cloud; 360dialog keeps the per-number one,
  # the only use left for /webhooks/whatsapp/:phone_number.
  def webhook_url
    return self.class.unified_webhook_url if provider == 'whatsapp_cloud'

    "#{ENV.fetch('FRONTEND_URL', nil)}/webhooks/whatsapp/#{phone_number}"
  end

  def accepted_webhook_urls
    [webhook_url]
  end

  def self.global_webhook_verify_token
    GlobalConfig.get_value(GLOBAL_WEBHOOK_VERIFY_TOKEN_CONFIG).to_s.strip.presence
  end

  # The callback URL and verify token to register with Meta: always the single URL and the Super Admin
  # token, the only one the single URL accepts. Without that token Meta's check would fail, so stop here.
  def webhook_registration
    global_token = self.class.global_webhook_verify_token
    raise WebhookVerifyTokenMissing, I18n.t('errors.whatsapp.webhook_verify_token_missing') if global_token.blank?

    [self.class.unified_webhook_url, global_token]
  end

  # Last characters of the access token, to show it masked: the full token never goes to the browser.
  def api_key_last_digits
    api_key = provider_config.to_h['api_key'].to_s
    api_key.length > 8 ? api_key.last(4) : nil
  end

  def app_secret_pending?
    manual_cloud_setup? && provider_config['app_secret'].blank?
  end

  def mark_message_templates_updated
    # rubocop:disable Rails/SkipsModelValidations
    update_column(:message_templates_last_updated, Time.zone.now)
    # rubocop:enable Rails/SkipsModelValidations
  end

  delegate :send_message, to: :provider_service
  delegate :send_template, to: :provider_service
  delegate :sync_templates, to: :provider_service
  delegate :media_url, to: :provider_service
  delegate :api_headers, to: :provider_service
  delegate :supports_reactions?, :send_reaction, :reaction_max_age, :reaction_status_by_webhook?, to: :provider_service

  def send_contact_info_request(identifier, message)
    raise NotImplementedError, 'Contact information requests require a WhatsApp Cloud provider' unless provider == 'whatsapp_cloud'

    Whatsapp::Providers::WhatsappCloudContactInfoRequestService.perform(self, identifier, message)
  end

  def setup_webhooks(is_coexistence: nil)
    perform_webhook_setup(is_coexistence: is_coexistence)
  rescue WebhookVerifyTokenMissing
    # An installation setting, not the inbox's Meta access: no reauthorization prompt.
    Rails.logger.error "[WHATSAPP] Webhook setup skipped: no webhook verify token in Super Admin (channel #{id})"
  rescue StandardError => e
    Rails.logger.error "[WHATSAPP] Webhook setup failed: #{e.message}"
    prompt_reauthorization!
  end

  private

  # The inbox API does not send the access token or the app secret to the browser, so the settings forms send
  # provider_config back without them: keep the saved ones unless new ones come in.
  def keep_saved_secrets
    return if whatsapp_web? || !will_save_change_to_provider_config?

    saved = provider_config_in_database.to_h.slice(*KEPT_SECRETS).compact_blank
    missing = saved.reject { |key, _| provider_config.to_h[key].present? }
    self.provider_config = provider_config.to_h.merge(missing) if missing.any?
  end

  def ensure_webhook_token
    return unless provider == 'default'

    # Derived for existing channels so concurrent saves register the same token with 360dialog.
    provider_config['webhook_token'] ||= if new_record?
                                           SecureRandom.hex(16)
                                         else
                                           OpenSSL::HMAC.hexdigest('SHA256', Rails.application.secret_key_base, "whatsapp_webhook_token:#{id}")
                                         end
  end

  def validate_provider_config
    return if errors.any?
    return validate_waha_provider_config if waha?
    return validate_qr_provider_config if qr_provider?

    errors.add(:provider_config, 'Invalid Credentials') unless provider_service.validate_provider_config?
  end

  def manual_cloud_setup?
    provider == 'whatsapp_cloud' && provider_config['source'] != 'embedded_signup'
  end

  def app_secret_required?
    return false unless manual_cloud_setup?

    previous_config = provider_config_in_database.to_h
    new_record? || provider_in_database != 'whatsapp_cloud' ||
      previous_config['app_secret'].present? || previous_config['source'] == 'embedded_signup'
  end

  def validate_app_secret
    errors.add(:provider_config, 'App secret is required') if provider_config['app_secret'].blank?
  end

  # Logs only the embedded signup → manual migration (the save drops the
  # embedded_signup source marker), so credential rotations on inboxes that are
  # already manual stay silent.
  def log_credentials_transfer
    before, after = saved_change_to_provider_config
    return unless before&.dig('source') == 'embedded_signup' && after['source'] != 'embedded_signup'

    Rails.logger.info("[WHATSAPP_EMBEDDED_TO_MANUAL] success account_id=#{account_id} channel_id=#{id}")
  end

  def perform_webhook_setup(is_coexistence: nil)
    webhook_setup_service(is_coexistence: is_coexistence).perform
  end

  def webhook_setup_service(is_coexistence: nil)
    Whatsapp::WebhookSetupService.new(self, provider_config['business_account_id'], provider_config['api_key'], is_coexistence: is_coexistence)
  end

  def teardown_webhooks
    return teardown_waha_session if waha?
    return teardown_qr_session if qr_provider?

    Whatsapp::WebhookTeardownService.new(self).perform
  end

  def should_auto_setup_webhooks?
    # Embedded signup and Manual V2 run webhook setup explicitly so their API
    # responses can reflect the real result instead of swallowing callback errors.
    explicitly_configured_sources = %w[embedded_signup manual_setup_v2]
    provider == 'whatsapp_cloud' && explicitly_configured_sources.exclude?(provider_config['source'])
  end
end
