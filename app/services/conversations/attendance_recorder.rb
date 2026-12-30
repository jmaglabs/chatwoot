# "Só o atribuído responde" (Conversations::ReplyRule): when a person changes who a conversation being
# answered is assigned to, tells everyone involved in a window (ConversationAttendanceNotice).
#   - Taken from a colleague (an administrator, or anyone after the idle time): the colleague goes on
#     answering it together, and is told.
#   - Passed on: who gets it is told, and so is who had it, unless they passed it on themselves.
#   - Left with nobody (a team, or the AI): who answered it is told.
# Runs inside the save of the conversation (AttendanceHandler). What the system, an automation or the AI
# changes tells nobody, nor does a conversation already resolved or still waiting to be taken.
class Conversations::AttendanceRecorder
  # left_ids: the people who answered it together and left with this change.
  def initialize(conversation, left_ids: [])
    @conversation = conversation
    @left_ids = left_ids
    @actor = Current.user
  end

  # What the conversation writes about a takeover ({ previous_name:, minutes: }); nil when it is not one.
  def perform
    return unless records?

    taken? ? record_takeover : record_handover
  end

  private

  attr_reader :conversation, :actor

  def records?
    Conversations::PendingRule.person_acting? && Conversations::ReplyRule.enabled?(conversation.account) && previous.present? && being_answered?
  end

  def previous
    @previous ||= conversation.account.users.find_by(id: conversation.assignee_id_before_last_save)
  end

  def being_answered?
    before = conversation.status_before_last_save
    return false if before == 'resolved'

    before != 'pending' || !Conversations::PendingRule.applies_to?(conversation)
  end

  def taken?
    conversation.assignee_id == actor.id
  end

  def record_takeover
    if conversation.inbox.assignable_agents.include?(previous)
      conversation.conversation_co_assignees.find_or_create_by!(user_id: previous.id) { |row| row.created_by = actor }
    end
    tell('taken_over', previous.id)
    { previous_name: previous.name, minutes: administrator? ? nil : waited_minutes }
  end

  def record_handover
    tell('transferred', conversation.assignee_id, note_message: conversation.transfer_note) if conversation.assignee_id.present?
    tell('moved', previous.id)
    @left_ids.each { |user_id| tell('moved', user_id) } if conversation.assignee_id.blank?
    nil
  end

  def tell(kind, user_id, **)
    return if user_id == actor.id

    conversation.attendance_notices.create!(kind: kind, user_id: user_id, actor: actor, **)
  end

  def administrator?
    AccountUser.find_by(account_id: conversation.account_id, user_id: actor.id)&.administrator?
  end

  def waited_minutes
    since = conversation.waiting_since
    since.blank? ? 0 : ((Time.current - since) / 60).floor
  end
end
