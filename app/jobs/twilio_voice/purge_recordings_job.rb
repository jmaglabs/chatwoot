# The conversation of these calls was deleted: our copy of their recordings goes away too.
class TwilioVoice::PurgeRecordingsJob < ApplicationJob
  queue_as :low

  def perform(call_ids)
    TwilioVoiceCall.where(id: call_ids).find_each(&:purge_recordings!)
  end
end
