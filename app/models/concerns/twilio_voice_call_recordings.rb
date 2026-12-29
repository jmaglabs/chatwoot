# Our copy of the recordings that Twilio makes of a call: one file per RecordingSid, in the order of `recording_sids`
# (a transferred call has more than one). Twilio keeps the original, which Chatwoot never deletes.
#
# `details['recordings_purged_at']`: the copies were deleted to protect the customer's data; a download still running
# or a repeated callback does not bring them back.
module TwilioVoiceCallRecordings
  extend ActiveSupport::Concern

  included do
    has_many_attached :recordings
  end

  def stored_recording(sid)
    recordings.find { |file| file.filename.to_s == TwilioVoiceCallRecordings.filename(sid) } if sid.present?
  end

  def self.filename(sid)
    "#{sid}.mp3"
  end

  # The conversation is always there while the call is: without it, it was deleted with everything said in it.
  def recording_wanted?(sid)
    conversation_id.present? && details['recordings_purged_at'].blank? && recording_sids.include?(sid) && stored_recording(sid).nil?
  end

  # False when the copy is not wanted any more (repeated callback, or deleted during the download).
  def store_recording!(sid, blob)
    with_lock do
      next false unless recording_wanted?(sid)

      recordings.attach(blob)
    end
  end

  # The call stays for the reports, without our copy of what was said in it. Marked even with no recording yet: Twilio
  # may still send it. Returns how many files were deleted.
  def purge_recordings!
    files = with_lock do
      update!(details: details.except(Crm::Ai::CallText::KEY).merge('recordings_purged_at' => Time.current.to_i))
      recordings.to_a
    end
    files.each(&:purge_later).size
  end
end
