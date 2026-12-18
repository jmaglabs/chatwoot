# "Receber ligações" and "Fazer ligações" switches of a WhatsApp Cloud API inbox (JMAG Labs fork).
# Stored in provider_config so no migration is needed. `calling_enabled` is set together so the
# core webhook setup keeps the `calls` field subscribed for embedded-signup inboxes.
module WhatsappVoiceCallSettings
  extend ActiveSupport::Concern

  DEPENDENT_VOICE_CALL_CHOICES = %w[make_voice_calls record_voice_calls transcribe_voice_calls].freeze

  def receive_voice_calls?
    provider == 'whatsapp_cloud' && provider_config['receive_voice_calls'] == true
  end

  # Agents may call customers (business-initiated, billed per minute by Meta). Needs calls turned on.
  def make_voice_calls?
    receive_voice_calls? && provider_config['make_voice_calls'] == true
  end

  # The other choices depend on this switch, so they go off together and never come back on by themselves: calls made are
  # paid and Meta announced that recording and transcription will be.
  def update_receive_voice_calls!(enabled)
    raise ArgumentError, 'WhatsApp calls need a WhatsApp Cloud API inbox' unless provider == 'whatsapp_cloud'

    changes = { 'receive_voice_calls' => enabled, 'calling_enabled' => enabled }
    changes.merge!(DEPENDENT_VOICE_CALL_CHOICES.index_with(false)) unless enabled && receive_voice_calls?
    self.provider_config = provider_config.merge(changes)
    save!(validate: false)
    resubscribe_voice_call_webhook
  end

  def update_make_voice_calls!(enabled)
    raise ArgumentError, 'WhatsApp calls need a WhatsApp Cloud API inbox' unless provider == 'whatsapp_cloud'

    self.provider_config = provider_config.merge('make_voice_calls' => enabled)
    save!(validate: false)
  end

  # Meta only turns Calling on for a number when an app is subscribed to `calls`. Embedded-signup inboxes
  # subscribe it here; manual inboxes do it in the Meta app. Returns whether it was subscribed.
  def subscribe_voice_call_webhook
    return false unless provider_config['source'] == 'embedded_signup'

    Whatsapp::WebhookSetupService.new(self).register_callback(with_calls: true)
    true
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] calls subscription failed channel_id=#{id}: #{e.message}")
    false
  end

  # A `calls` webhook arrived, so the field is subscribed at Meta. Kept in Redis: no write on the channel per event.
  def mark_voice_call_event_received!
    ::Redis::Alfred.setex(voice_call_event_key, Time.current.iso8601, 400.days)
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] could not record calls event channel_id=#{id}: #{e.message}")
  end

  # Last `calls` webhook received (Redis), or the last stored call of the inbox as a fallback.
  def last_voice_call_event_at
    marked = ::Redis::Alfred.get(voice_call_event_key)
    marked_at = Time.zone.parse(marked) if marked.present?
    stored_at = WhatsappVoiceCall.where(inbox_id: inbox&.id).maximum(:created_at) if inbox
    [marked_at, stored_at].compact.max
  rescue StandardError
    nil
  end

  private

  def voice_call_event_key
    format(::Redis::Alfred::WHATSAPP_CALLS_LAST_EVENT, channel_id: id)
  end

  # Only embedded-signup inboxes have their webhook managed by Chatwoot; manual inboxes subscribe `calls` in the Meta app.
  def resubscribe_voice_call_webhook
    return unless provider_config['source'] == 'embedded_signup'

    Whatsapp::WebhookSetupService.new(self).register_callback
  rescue StandardError => e
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] webhook re-subscribe failed channel_id=#{id}: #{e.message}")
  end
end
