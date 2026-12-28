# The conversation of these calls was deleted: their recordings and transcripts go away too.
# The files first, and not through the calls: when a whole inbox or account is deleted, the database removes the calls
# before this job runs, and the files stay.
class Whatsapp::VoiceCalls::PurgeCapturesJob < ApplicationJob
  queue_as :low

  def perform(call_ids)
    ActiveStorage::Attachment.where(record_type: 'WhatsappVoiceCall', record_id: call_ids).find_each(&:purge_later)
    WhatsappVoiceCall.where(id: call_ids).find_each(&:purge_captures!)
  end
end
