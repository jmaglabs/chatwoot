# Answering a conversation together ("Também atendem", ConversationCoAssignee) by invitation.
#   invite!  the responsible person or an administrator asks colleagues of the inbox, with an optional
#            private note; they answer the customer only after accepting
#   accept!, refuse!  what the invited person chooses
#   leave!   a guest stops answering it
#   remove!  the responsible person or an administrator takes a guest out, or the invitation back
# Each one is written in the conversation, told in a window to who it matters to
# (ConversationAttendanceNotice) and shown on every screen. Who may do it is decided by the callers
# (Conversations::ReplyRule#manages?). An invitation ends with the attendance (AttendanceHandler).
class Conversations::Invitations
  MAX_NOTE = Crm::AttendanceHandover::MAX_NOTE

  class Error < StandardError
    attr_reader :key

    def initialize(key)
      @key = key
      super(I18n.t("conversations.attendance.errors.#{key}"))
    end
  end

  def initialize(conversation:, user:)
    @conversation = conversation
    @user = user
  end

  def invite!(people, note: nil)
    note = note.to_s.strip
    raise Error, :note_long if note.length > MAX_NOTE

    people = people.uniq
    @conversation.with_lock do
      ensure_still_manages!
      ensure_attended!
      raise Error, :not_assignable if (people - assignable_agents).any?

      people.reject! { |person| answering_ids.include?(person.id) }
      raise Error, :nobody_to_invite if people.empty?

      message = add_note(note)
      people.each { |person| tell('invite', person, note_message: message) }
    end
    announce(:invited, user_name: @user.name, names: names_of(people))
  end

  def accept!(invite)
    @conversation.with_lock do
      ensure_open!(invite)
      raise Error, :not_assignable unless assignable_agents.include?(@user)

      invite.close!('accepted')
      @conversation.conversation_co_assignees.find_or_create_by!(user: @user) { |row| row.created_by = invite.actor }
      tell_inviter('invite_accepted', invite)
    end
    announce(:accepted, user_name: @user.name, names: inviter_name(invite))
  end

  def refuse!(invite)
    @conversation.with_lock do
      ensure_open!(invite)
      invite.close!('refused')
      tell_inviter('invite_refused', invite)
    end
    announce(:refused, user_name: @user.name, names: inviter_name(invite))
  end

  def leave!
    @conversation.with_lock do
      stop_answering(@user)
      tell('guest_left', @conversation.assignee)
    end
    announce(:left, user_name: @user.name)
  end

  def remove!(person)
    kind = @conversation.with_lock do
      ensure_still_manages!
      invite = @conversation.open_invites.find_by(user_id: person.id)
      next invite.close!('cancelled') && :invite_cancelled if invite

      stop_answering(person)
      tell('guest_removed', person)
      :guest_removed
    end
    announce(kind, user_name: @user.name, names: person.name)
  end

  private

  def assignable_agents
    @assignable_agents ||= @conversation.inbox.assignable_agents
  end

  def answering_ids
    @answering_ids ||= [@conversation.assignee_id, *@conversation.conversation_co_assignees.pluck(:user_id),
                        *@conversation.open_invites.pluck(:user_id)]
  end

  # Asked again under the lock: an administrator may have taken it meanwhile.
  def ensure_still_manages!
    raise Error, :not_yours unless Conversations::ReplyRule.new(conversation: @conversation, user: @user).manages?
  end

  # Somebody has it and it is not over.
  def ensure_attended!
    raise Error, :needs_responsible if @conversation.assignee_id.blank? || Conversations::PendingRule.waiting_to_be_taken?(@conversation)
    raise Error, :resolved if @conversation.resolved?
  end

  def ensure_open!(invite)
    raise Error, :invite_over if invite.reload.closed_at.present?
  end

  # The AI alerts the person took stay with the responsible one.
  def stop_answering(person)
    raise Error, :not_answering unless @conversation.conversation_co_assignees.where(user_id: person.id).delete_all.positive?

    Crm::AttendanceHandover.pass_alerts(@conversation, from: person.id, to: @conversation.assignee_id)
  end

  def tell(kind, person, **)
    return if person.nil? || (person.id == @user.id && kind != 'invite')

    @conversation.attendance_notices.create!(kind: kind, user: person, actor: @user, **)
  end

  # The person who invited and the responsible one, who may be another by now.
  def tell_inviter(kind, invite)
    [invite.actor, @conversation.assignee].compact.uniq.each { |person| tell(kind, person) }
  end

  def add_note(note)
    return if note.blank?

    Messages::MessageBuilder.new(@user, @conversation, { content: note, private: true, message_type: :outgoing }).perform
  end

  def inviter_name(invite)
    (invite.actor || @conversation.assignee)&.name
  end

  def names_of(people)
    Conversations::ActivityNote.new(@conversation).in_account_locale { people.map(&:name).sort_by(&:downcase).to_sentence }
  end

  def announce(kind, **)
    Conversations::ActivityNote.new(@conversation).write("attendance.#{kind}", **)
    @conversation.reload.reset_attendance
    @conversation.dispatch_conversation_updated_event
  end
end
