# The conversation of these calls was deleted: their recordings and transcripts go away too.
class Whatsapp::VoiceCalls::PurgeCapturesJob < ApplicationJob
  queue_as :low

  def perform(call_ids)
    WhatsappVoiceCall.where(id: call_ids).find_each(&:purge_captures!)
  end
end
