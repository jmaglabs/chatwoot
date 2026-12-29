# Ligações: WhatsApp, phone and video, once they end. The actor is who talked; a missed call has nobody.
class ActivityLog::Sources::Calls < ActivityLog::Sources::Base
  AI_ANSWERED = "twilio_voice_calls.agent_id IS NULL AND twilio_voice_calls.direction = 'inbound' " \
                "AND twilio_voice_calls.details->'ai'->>'started_at' IS NOT NULL " \
                "AND twilio_voice_calls.details->'ai'->>'handed_off_at' IS NULL".freeze

  def all
    [whatsapp, phone, video]
  end

  private

  def whatsapp
    source('whatsapp_call', scoped(WhatsappVoiceCall).where.not(status: WhatsappVoiceCall::LIVE_STATUSES),
           user: :agent_id, nobody: nil, includes: [:agent, :contact, :inbox, :conversation]) do |call|
      row('call', person(call.agent), call_data('whatsapp', call))
    end
  end

  def phone
    ai_calls = ->(scope, id) { id ? scope.none : scope.where(AI_ANSWERED) }
    source('phone_call', scoped(TwilioVoiceCall).where.not(status: TwilioVoiceCall::LIVE_STATUSES),
           user: :agent_id, nobody: nil, who: { ai: ai_calls }, includes: [:agent, :contact, :inbox, :conversation]) do |call|
      actor = person(call.agent) || (ActivityLog::Actor.new(type: 'ai', name: call.details.dig('ai', 'agent_name').presence) if call.answered_by_ai?)
      row('call', actor, call_data('twilio', call))
    end
  end

  def video
    source('video_call', scoped(ConversationVideoCall).ended, user: :created_by_id, includes: [:created_by, WHERE]) do |call|
      row('call', person_or_automation(call.created_by),
          channel: 'video', display_id: call.display_id, direction: 'outbound', status: call.guest_joined_at ? 'completed' : 'no_answer',
          duration_seconds: call.duration_seconds, **conversation_data(call.conversation))
    end
  end

  def call_data(channel, call)
    { channel: channel, call_id: call.id, display_id: call.display_id, direction: call.direction, status: call.status,
      duration_seconds: call.duration_seconds, conversation_id: call.conversation&.display_id,
      contact_name: call.contact&.name.presence, inbox_name: call.inbox&.name }
  end
end
