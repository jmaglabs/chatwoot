# Closes a video call room whose link or maximum duration ran out. When the contact joined after
# the job was scheduled, the deadline moved forward, so the job schedules itself again.
class ConversationVideoCalls::ExpireJob < ApplicationJob
  queue_as :medium

  def perform(call_id)
    call = ConversationVideoCall.find_by(id: call_id)
    return if call.blank? || !call.live?
    return self.class.set(wait_until: call.expires_at).perform_later(call.id) if call.expires_at.future?

    ConversationVideoCalls::RoomService.new(conversation: call.conversation, user: nil).finish!(call, reason: 'expired')
  end
end
