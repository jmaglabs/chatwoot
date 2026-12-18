# "Gravar ligações" and "Transcrever ligações" of a WhatsApp Cloud API inbox (JMAG Labs fork), for calls received and made.
# Meta records and transcribes; Chatwoot asks for it in each call and both sides hear an announcement with the purpose.
# Stored in provider_config, so no migration is needed. One purpose and one language for both: with both on,
# Meta plays a single announcement with the values of `recording`.
module WhatsappVoiceCallCaptureSettings
  extend ActiveSupport::Concern

  # Meta's "Supported announcement languages".
  LANGUAGES = %w[pt en en_US en_AU en_CA en_GB en_IN en_NZ es es_ES fr de it nl hi kn te vi].freeze
  DEFAULT_LANGUAGE = 'pt'.freeze
  PURPOSE_LIMIT = 250

  def record_voice_calls?
    provider == 'whatsapp_cloud' && provider_config['record_voice_calls'] == true
  end

  def transcribe_voice_calls?
    provider == 'whatsapp_cloud' && provider_config['transcribe_voice_calls'] == true
  end

  def voice_call_capture_settings
    {
      record: record_voice_calls?,
      transcribe: transcribe_voice_calls?,
      purpose: provider_config['voice_call_capture_purpose'].to_s,
      language: provider_config['voice_call_capture_language'].presence || DEFAULT_LANGUAGE
    }
  end

  # Fields of `connect` and `accept` at Meta. Off: nothing is sent.
  def voice_call_capture_params
    settings = voice_call_capture_settings
    announced = { status: 'ENABLED', purpose: settings[:purpose], announcement_language: settings[:language] }
    { recording: (announced if settings[:record]), transcription: (announced if settings[:transcribe]) }.compact
  end

  # The same choices with our names for the files, kept in each call (WhatsappVoiceCallCaptures#captures_requested).
  def voice_call_captures
    [('recording' if record_voice_calls?), ('transcript' if transcribe_voice_calls?)].compact
  end

  # Why these choices cannot be saved, or nil. Turning both off is always allowed.
  def voice_call_capture_error(record:, transcribe:, purpose:, language:)
    return unless record || transcribe
    return 'receive_calls_off' unless receive_voice_calls?
    return 'purpose_required' if purpose.blank?
    return 'purpose_too_long' if purpose.length > PURPOSE_LIMIT

    'language_invalid' unless LANGUAGES.include?(language)
  end

  # With both off, a purpose or language that Meta would refuse is left out and the saved one stays.
  def update_voice_call_capture!(record:, transcribe:, purpose:, language:)
    changes = { 'record_voice_calls' => record, 'transcribe_voice_calls' => transcribe }
    changes['voice_call_capture_purpose'] = purpose if purpose.length <= PURPOSE_LIMIT
    changes['voice_call_capture_language'] = language if LANGUAGES.include?(language)
    self.provider_config = provider_config.merge(changes)
    save!(validate: false)
  end
end
