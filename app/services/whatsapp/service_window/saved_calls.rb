# Passes to the recorder the calls stored before the service window had its own record: they moved the window at Meta
# too. Safe to run again: a call that already has its event is left alone, and an older call never moves a newer window.
class Whatsapp::ServiceWindow::SavedCalls
  def perform
    without_event.find_each do |call|
      Whatsapp::ServiceWindow::Recorder.new(call.conversation).call(call) if call.conversation.present?
    end
  end

  private

  def without_event
    WhatsappVoiceCall.where.not(conversation_id: nil).where(<<~SQL.squish)
      NOT EXISTS (
        SELECT 1 FROM whatsapp_service_window_events events
        WHERE events.inbox_id = whatsapp_voice_calls.inbox_id
        AND events.event_key = 'call:' || whatsapp_voice_calls.id
      )
    SQL
  end
end
