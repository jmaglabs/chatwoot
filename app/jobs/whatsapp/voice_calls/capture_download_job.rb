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

  # Meta's webhook example shows the hash in base64, but the real event (and GET /<MEDIA_ID>) brings it in hexadecimal.
  def check_integrity!(file, sha256)
    digest = Digest::SHA256.file(file.path)
    return if sha256.blank? || sha256 == digest.base64digest || sha256.casecmp?(digest.hexdigest)

    raise Whatsapp::VoiceCalls::ApiClient::Error.new('downloaded file does not match its sha256', code: 'integrity')
  end

  # Uploaded before it is linked to the call: a storage failure never leaves a call pointing to a missing file.
  def store(call, kind, file)
    blob = upload(file, filename: "call-#{call.id}.#{EXTENSION.fetch(kind)}", content_type: CONTENT_TYPE.fetch(kind))
    stored = call.store_capture!(kind, blob)
    Whatsapp::VoiceCalls::Notifier.new(call).captures_updated! if stored
  rescue ActiveRecord::RecordNotFound
    Rails.logger.info("[WHATSAPP_VOICE_CALL] call deleted during the download call_id=#{call.id}")
  ensure
    blob&.purge unless stored
  end

  # Each storage service raises its own errors: any of them is tried again and, in the end, shown in the conversation.
  def upload(file, **attributes)
    blob = ActiveStorage::Blob.build_after_unfurling(io: file, identify: false, **attributes)
    blob.upload_without_unfurling(file)
    blob.tap(&:save!)
  rescue StandardError => e
    raise Whatsapp::VoiceCalls::ApiClient::Error.new("could not store the file (#{e.class})", code: 'storage')
  end
end
