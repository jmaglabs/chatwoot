# "Receber ligações" and "Fazer ligações" switches of a WhatsApp Cloud API inbox (JMAG Labs fork).
# Stored in provider_config so no migration is needed. `calling_enabled` is set together so the
# core webhook setup keeps the `calls` field subscribed for embedded-signup inboxes.
module WhatsappVoiceCallSettings
  extend ActiveSupport::Concern

  def receive_voice_calls?
    provider == 'whatsapp_cloud' && provider_config['receive_voice_calls'] == true
  end

  # Agents may call customers (business-initiated, billed per minute by Meta). Needs calls turned on.
  def make_voice_calls?
    receive_voice_calls? && provider_config['make_voice_calls'] == true
  end

  def update_receive_voice_calls!(enabled)
    raise ArgumentError, 'WhatsApp calls need a WhatsApp Cloud API inbox' unless provider == 'whatsapp_cloud'

    self.provider_config = provider_config.merge('receive_voice_calls' => enabled, 'calling_enabled' => enabled)
    save!(validate: false)
    resubscribe_voice_call_webhook
  end

  def update_make_voice_calls!(enabled)
    raise ArgumentError, 'WhatsApp calls need a WhatsApp Cloud API inbox' unless provider == 'whatsapp_cloud'

    self.provider_config = provider_config.merge('make_voice_calls' => enabled)
    save!(validate: false)
  end

  private

  # Only embedded-signup inboxes have their webhook managed by Chatwoot; manual inboxes subscribe `calls` in the Meta app.
  def resubscribe_voice_call_webhook
    return unless provider_config['source'] == 'embedded_signup'

    Whatsapp::WebhookSetupService.new(self).register_callback
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] webhook re-subscribe failed channel_id=#{id}: #{e.message}")
  end
end
