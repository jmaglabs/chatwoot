# The conversation of these calls was deleted: our copy of their recordings goes away too.
# Found by the files, not by the calls: when a whole inbox or account is deleted, the database removes the calls before
# this job runs, and the files stay.
class TwilioVoice::PurgeRecordingsJob < ApplicationJob
  queue_as :low

  def perform(call_ids)
    ActiveStorage::Attachment.where(record_type: 'TwilioVoiceCall', record_id: call_ids).find_each(&:purge_later)
  end
end
