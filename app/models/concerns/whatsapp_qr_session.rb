# WhatsApp inboxes linked by QR code through Evolution API, Uazapi or Z-API (Whatsapp::Qr). The
# provider URL and key are installation settings (Super Admin); the inbox keeps only its instance,
# the encrypted instance token and the secrets Chatwoot generated for its webhook.
module WhatsappQrSession
  extend ActiveSupport::Concern

  # Generated or validated by the server; never taken as they come from the API.
  QR_PROTECTED_CONFIG_KEYS = %w[instance instance_token_ciphertext webhook_token webhook_secret status me_id me_name phone_mismatch
                                last_error].freeze
  # Typed on the inbox form (Z-API); turned into protected keys and never stored as typed.
  QR_INPUT_KEYS = %w[instance_id instance_token].freeze
  # Never sent to the browser.
  QR_SECRET_CONFIG_KEYS = %w[instance_token_ciphertext webhook_token webhook_secret].freeze

  included do
    before_validation :protect_qr_config, if: :qr_provider?
    validate :validate_qr_provider_switch, on: :update
    after_commit :setup_qr_session, on: :create, if: :qr_provider?
  end

  def qr_provider?
    Whatsapp::Qr::Providers.qr?(provider)
  end

  # WhatsApp Web providers: a regular WhatsApp account linked by QR code, without Meta templates or
  # the 24 hour service window.
  def whatsapp_web?
    waha? || qr_provider?
  end

  def qr_session_service
    Whatsapp::Qr::SessionService.new(self)
  end

  def qr_instance_token
    Whatsapp::Qr::Secret.decrypt(provider_config.to_h['instance_token_ciphertext'])
  end

  # Server side writes of the connection state; skips validations and callbacks like write_waha_state!.
  def write_qr_state!(attributes)
    attributes = attributes.stringify_keys
    if attributes.key?('instance_token')
      token = attributes.delete('instance_token')
      attributes['instance_token_ciphertext'] = Whatsapp::Qr::Secret.encrypt(token) if token.present?
    end
    self.provider_config = provider_config.merge(attributes)
    # rubocop:disable Rails/SkipsModelValidations
    update_columns(provider_config: provider_config, updated_at: Time.current)
    # rubocop:enable Rails/SkipsModelValidations
  end

  private

  # On :base, so the inbox form shows the sentence as it is, without an attribute name in front.
  def validate_qr_provider_config
    return unless new_record?

    settings = Whatsapp::Qr::Settings.for(provider)
    return errors.add(:base, I18n.t('errors.whatsapp.qr.not_configured', provider: qr_label)) unless settings.available?

    validate_qr_instance_input if provider == 'zapi'
  end

  def validate_qr_instance_input
    adapter = Whatsapp::Qr::Providers.adapter_class(provider)
    valid = adapter.valid_instance_value?(provider_config['instance']) && @qr_instance_token_input.present? &&
            adapter.valid_instance_value?(@qr_instance_token_input)
    return errors.add(:base, I18n.t('errors.whatsapp.qr.instance_invalid', provider: qr_label)) unless valid

    errors.add(:base, I18n.t('errors.whatsapp.qr.encryption_unavailable')) unless Whatsapp::Qr::Secret.available?
  end

  # A new inbox gets its instance name and webhook secrets here. On updates the stored values win, so
  # no API call can point an inbox at another instance.
  def protect_qr_config
    incoming = provider_config.to_h
    typed = incoming.slice(*QR_INPUT_KEYS)
    incoming = incoming.except(*QR_PROTECTED_CONFIG_KEYS, *QR_INPUT_KEYS)
    self.provider_config = incoming.merge(new_record? ? generated_qr_config(typed) : stored_qr_config)
  end

  def generated_qr_config(typed)
    config = { 'webhook_token' => SecureRandom.hex(24), 'webhook_secret' => SecureRandom.hex(32), 'status' => 'STARTING' }
    if provider == 'zapi'
      @qr_instance_token_input = typed['instance_token'].to_s.strip
      config['instance'] = typed['instance_id'].to_s.strip
      if Whatsapp::Qr::Secret.available? && @qr_instance_token_input.present?
        config['instance_token_ciphertext'] = Whatsapp::Qr::Secret.encrypt(@qr_instance_token_input)
      end
    else
      config['instance'] = "cw_#{account_id}_#{SecureRandom.hex(6)}"
    end
    config
  end

  def validate_qr_provider_switch
    return unless will_save_change_to_provider?
    return unless Whatsapp::Qr::Providers.qr?(provider_in_database) || qr_provider?

    errors.add(:provider, 'cannot be changed to or from a QR code provider')
  end

  def stored_qr_config
    provider_config_in_database.to_h.slice(*QR_PROTECTED_CONFIG_KEYS)
  end

  def qr_label
    Whatsapp::Qr::Providers.adapter_class(provider).label
  end

  def setup_qr_session
    qr_session_service.ensure!
  rescue StandardError => e
    Rails.logger.error "[WHATSAPP_QR] #{provider} setup failed for channel #{id}: #{e.message}"
  end

  def teardown_qr_session
    qr_session_service.destroy!
  rescue StandardError => e
    # before_destroy must never block an inbox delete.
    Rails.logger.error "[WHATSAPP_QR] #{provider} removal failed for channel #{id}: #{e.message}"
  end
end
