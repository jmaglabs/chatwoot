# Meta had its time to send the recording and the transcript of a call: the line in the conversation says what did not
# come. If the file comes later, it replaces the notice.
class Whatsapp::VoiceCalls::MissingCapturesJob < ApplicationJob
  queue_as :low

  def perform(call_id)
    call = WhatsappVoiceCall.find_by(id: call_id)
    Whatsapp::VoiceCalls::Notifier.new(call).captures_updated! if call&.missing_captures.present?
  end
end
