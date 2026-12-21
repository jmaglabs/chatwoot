# "Atendimento por voz com IA" of a "Ligação (Twilio)" inbox (TwilioVoice::Ai::Settings):
# off by default, so existing inboxes keep ringing the agents as before.
class AddAiVoiceSettingsToChannelTwilioVoice < ActiveRecord::Migration[7.1]
  def change
    add_column :channel_twilio_voice, :ai_voice_settings, :jsonb, null: false, default: {}
  end
end
