# Recordings and transcripts of WhatsApp calls, and our copy of the recordings of Twilio calls, are deleted with the
# conversation (or the contact, whose conversations go with them). The database only clears the conversation of the
# call, so the calls are listed before the delete.
module ConversationCallCaptures
  extend ActiveSupport::Concern

  included do
    before_destroy :list_recorded_calls
    after_destroy_commit :purge_call_captures
  end

  private

  def list_recorded_calls
    @voice_call_ids = WhatsappVoiceCall.where(conversation_id: id).ids
    @twilio_call_ids = TwilioVoiceCall.where(conversation_id: id).where.not(recording_sid: nil).ids
  end

  def purge_call_captures
    Whatsapp::VoiceCalls::PurgeCapturesJob.perform_later(@voice_call_ids) if @voice_call_ids.present?
    TwilioVoice::PurgeRecordingsJob.perform_later(@twilio_call_ids) if @twilio_call_ids.present?
  end
end
