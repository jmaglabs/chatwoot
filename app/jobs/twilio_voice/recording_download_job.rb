# Keeps our copy of a recording that Twilio says is ready (TwilioVoice::StatusUpdate#recording): the agents' part,
# the AI's and the voicemail. It insists for about a day and a half; until it works, or if it never does,
# the call is heard from Twilio (TwilioVoice::RecordingReader). Nothing is deleted at Twilio.
class TwilioVoice::RecordingDownloadJob < ApplicationJob
  queue_as :default

  retry_on TwilioVoice::RecordingFetcher::Error, wait: :polynomially_longer, attempts: 15 do |job, error|
    Rails.logger.error("[TWILIO_VOICE] recording not copied call_id=#{job.arguments.first}: #{error.message}")
  end

  def perform(call_id, sid)
    call = TwilioVoiceCall.find_by(id: call_id)
    return unless call&.recording_wanted?(sid)

    file = TwilioVoice::RecordingFetcher.new(call, part: call.recording_sids.index(sid)).download
    blob = upload(file, TwilioVoiceCallRecordings.filename(sid))
    stored = call.store_recording!(sid, blob)
  rescue ActiveRecord::RecordNotFound
    Rails.logger.info("[TWILIO_VOICE] call deleted during the download call_id=#{call_id}")
  ensure
    file&.close!
    blob&.purge unless stored
  end

  private

  # Uploaded before it is linked to the call: a storage failure never leaves a call pointing to a missing file.
  # Each storage service raises its own errors: any of them is tried again.
  def upload(file, filename)
    blob = ActiveStorage::Blob.build_after_unfurling(io: file, identify: false, filename: filename, content_type: 'audio/mpeg')
    blob.upload_without_unfurling(file)
    blob.tap(&:save!)
  rescue StandardError => e
    raise TwilioVoice::RecordingFetcher::Error, "storage #{e.class}"
  end
end
