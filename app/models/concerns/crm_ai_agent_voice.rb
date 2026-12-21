# Respostas em áudio, in the Configuração of a CrmAiAgent (Crm::Ai::Voice):
# voice_reply 'off', 'when_audio' (when the customer sent an audio) or 'always';
# the voice service, the voice and the speed (nil = normal). A missing key never
# blocks saving: the agent answers in text until there is one, and Execuções says why.
module CrmAiAgentVoice
  extend ActiveSupport::Concern

  included do
    # A number, not a decimal, so a saved draft or version compares equal.
    attribute :voice_speed, :float

    validates :voice_reply, inclusion: { in: Crm::Ai::Voice::MODES, message: ->(*) { error_text(:voice_reply_invalid) } }, if: :voice_column?
    validates :voice_provider, inclusion: { in: Crm::Ai::Voice::PROVIDER_IDS, message: ->(*) { error_text(:voice_provider_invalid) } },
                               allow_nil: true, if: :voice_column?
    validates :voice_id, format: { with: Crm::Ai::Voice::VOICE_ID_FORMAT, message: ->(*) { error_text(:voice_invalid) } },
                         allow_nil: true, if: :voice_column?
    validates :voice_speed, inclusion: { in: Crm::Ai::Voice::SPEEDS, message: ->(*) { error_text(:voice_speed_invalid) } },
                            allow_nil: true, if: :voice_column?

    before_validation :normalize_voice, if: :voice_column?
  end

  def voice_replies?
    voice_column? && voice_reply != 'off'
  end

  private

  # Older data migrations save this model before the column exists.
  def voice_column?
    has_attribute?(:voice_reply)
  end

  def normalize_voice
    self.voice_reply = voice_reply.to_s.strip.downcase.presence || 'off'
    self.voice_provider = voice_provider.to_s.strip.downcase.presence
    self.voice_id = voice_id.to_s.strip.presence
    self.voice_speed = nil if voice_speed.present? && (voice_speed.to_f - 1).abs < 0.001
    turn_off_removed_voice
  end

  # A service that left the list (OpenAI): an old version or an outside call
  # that still has it turns the audio off instead of failing to save.
  def turn_off_removed_voice
    return unless Crm::Ai::Voice::REMOVED_PROVIDERS.include?(voice_provider)

    self.voice_reply = 'off'
    self.voice_provider = nil
    self.voice_id = nil
    self.voice_speed = nil
  end
end
