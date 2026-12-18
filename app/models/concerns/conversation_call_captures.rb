# Recordings and transcripts of WhatsApp calls are deleted with the conversation (or the contact, whose conversations
# go with them). The database only clears the conversation of the call, so the calls are listed before the delete.
module ConversationCallCaptures
  extend ActiveSupport::Concern

  included do
    before_destroy { @voice_call_ids = WhatsappVoiceCall.where(conversation_id: id).ids }
    after_destroy_commit :purge_call_captures
  end

  private

  def purge_call_captures
    Whatsapp::VoiceCalls::PurgeCapturesJob.perform_later(@voice_call_ids) if @voice_call_ids.present?
  end
end
