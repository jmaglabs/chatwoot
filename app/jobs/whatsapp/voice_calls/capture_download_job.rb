# Downloads the recording or the transcript of a call from Meta to our storage. Meta keeps it for 7 days, so the job
# insists for about a day and a half (an expired token or a Meta outage has time to be fixed) before giving up.
class Whatsapp::VoiceCalls::CaptureDownloadJob < ApplicationJob
  queue_as :default

  MAX_SIZE = { 'recording' => 200.megabytes, 'transcript' => 30.megabytes }.freeze
  CONTENT_TYPE = { 'recording' => 'audio/ogg', 'transcript' => 'application/json' }.freeze
  EXTENSION = { 'recording' => 'ogg', 'transcript' => 'json' }.freeze

  retry_on Whatsapp::VoiceCalls::ApiClient::Error, wait: :polynomially_longer, attempts: 15 do |job, error|
    job.give_up(error)
  end

  def perform(call_id, kind)
    call = WhatsappVoiceCall.find_by(id: call_id)
    return if call.blank? || call.conversation_id.blank? || call.capture(kind)['status'] != 'pending'

    file = Whatsapp::VoiceCalls::ApiClient.new(call.inbox.channel).download_media(call.capture(kind)['media_id'], max_size: MAX_SIZE.fetch(kind))
    check_integrity!(file, call.capture(kind)['sha256'])
    store(call, kind, file)
  ensure
    file&.close!
  end

  def give_up(error)
    call_id, kind = arguments
    Rails.logger.warn("[WHATSAPP_VOICE_CALL] #{kind} not downloaded call_id=#{call_id}: #{error.message}")
    call = WhatsappVoiceCall.find_by(id: call_id)
    Whatsapp::VoiceCalls::Notifier.new(call).captures_updated! if call&.fail_capture!(kind)
  end

  private

  def check_integrity!(file, sha256)
    return if sha256.blank? || Digest::SHA256.file(file.path).base64digest == sha256

    raise Whatsapp::VoiceCalls::ApiClient::Error.new('downloaded file does not match its sha256', code: 'integrity')
  end

  # Uploaded before it is linked to the call: a storage failure never leaves a call pointing to a missing file.
  def store(call, kind, file)
    blob = ActiveStorage::Blob.create_and_upload!(io: file, filename: "call-#{call.id}.#{EXTENSION.fetch(kind)}",
                                                  content_type: CONTENT_TYPE.fetch(kind), identify: false)
    return blob.purge unless call.store_capture!(kind, blob)

    Whatsapp::VoiceCalls::Notifier.new(call).captures_updated!
  end
end
