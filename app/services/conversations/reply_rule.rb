# Who answers the customer in a conversation (account setting
# reply_only_assignee, on unless an administrator turns it off).
#   - Nobody assigned: only the AI (and automations) answer, until a person
#     takes the conversation ("Assumir").
#   - Someone assigned (the responsible person): only that person, and the
#     people who also answer it ("Também atendem", ConversationCoAssignee),
#     answer. The responsible person does not leave it with nobody: they pass
#     it on to a person or a team (Crm::AttendanceHandover) or invite somebody
#     to answer together (Conversations::Invitations). Those guests only
#     answer, conclude it or leave. The one exception: the responsible person
#     may give it back to the AI (Crm::AiHandoffsController#resolve).
#   - Who passes it on only gets it to somebody who can open it.
#   - Administrators take, transfer and invite in every conversation; who had
#     one taken from them goes on as a guest (Conversations::AttendanceRecorder).
#   - Anyone else writes private notes and organizes it (labels, priority).
#   - assignee_idle_minutes (15, 30, 60 or 120; off when blank): once the
#     customer has waited that long for an answer, anyone who can take
#     conversations takes it for themselves, as an administrator does.
# With "Conversa nova nasce pendente" (Conversations::PendingRule), nobody of the
# team answers a pending conversation before taking it, not even its assignee,
# whatever this setting says; anyone who can take conversations takes it.
# Private notes stay free for everyone. Bots, automations, campaigns,
# follow-ups, greeting and away messages and the AI do not go through it.
class Conversations::ReplyRule
  IDLE_CHOICES = [15, 30, 60, 120].freeze

  def self.enabled?(account)
    ActiveModel::Type::Boolean.new.cast(account.reply_only_assignee) != false
  end

  # Minutes the customer waits before others take the conversation; nil = off.
  def self.idle_minutes(account)
    minutes = account.assignee_idle_minutes.to_i
    IDLE_CHOICES.include?(minutes) ? minutes : nil
  end

  def initialize(conversation:, user:)
    @conversation = conversation
    @user = user
  end

  def enabled?
    self.class.enabled?(@conversation.account)
  end

  def can_reply?
    return false if waiting_to_be_taken?
    return true unless enabled? && @user.is_a?(User)

    assignee?
  end

  # :pending, :unassigned or :assigned_to_other, for the message of a refused reply.
  def refusal
    return if can_reply?
    return :pending if waiting_to_be_taken?

    @conversation.assignee_id.present? ? :assigned_to_other : :unassigned
  end

  # The one it is assigned to, who passes it on and invites others.
  def responsible?
    @user.is_a?(User) && @conversation.assignee_id == @user.id
  end

  # The assignee or a person who also answers it ("Também atendem"): both answer the customer.
  def assignee?
    return false unless @user.is_a?(User) && @conversation.assignee_id.present?

    @conversation.assignee_id == @user.id || co_assignee?
  end

  def co_assignee?
    ConversationCoAssignee.exists?(conversation_id: @conversation.id, user_id: @user.id)
  end

  # Transfers it, invites and takes guests out.
  def manages?
    free? || responsible? || administrator?
  end

  # The responsible person passes it on to somebody, never to nobody; an administrator chooses freely;
  # the others only take an idle one for themselves.
  def can_change_assignee?(new_assignee_id)
    return true if free? || administrator?
    return new_assignee_id.to_i.positive? if responsible?

    idle_takeover?(new_assignee_id)
  end

  # Concluding, snoozing, blocking and opening it: also the guests. A resolved one is reopened by anyone
  # (status 'open', or none for the button that changes to the other one), and nothing else.
  def can_change_status?(status = nil)
    holds_status? || (@conversation.resolved? && [nil, 'open', 'resolved'].include?(status.presence))
  end

  # May do any status change there.
  def holds_status?
    free? || assignee? || administrator?
  end

  # What a bulk action may not change there. Taking an idle one is done in the conversation, one by one.
  def refused_fields(fields)
    allowed = {
      assignee_id: -> { manages? && can_change_assignee?(fields[:assignee_id]) },
      team_id: -> { manages? },
      status: -> { fields[:status].blank? || can_change_status?(fields[:status].to_s) }
    }
    allowed.filter_map { |field, rule| field if fields.key?(field) && !rule.call }
  end

  # The team does not have the responsible person, who would leave it without a warning: it is a transfer.
  def team_takes_away?(team)
    !free? && team.present? && team.members.exclude?(@conversation.assignee)
  end

  def idle_takeover?(new_assignee_id)
    new_assignee_id.to_i == @user.id && @conversation.assignee_id.present? && !waiting_to_be_taken? && !assignee? && idle?
  end

  # A person still has to take it (Conversations::PendingRule).
  def waiting_to_be_taken?
    @user.is_a?(User) && Conversations::PendingRule.waiting_to_be_taken?(@conversation)
  end

  def administrator?
    return false unless @user.is_a?(User)

    AccountUser.find_by(account_id: @conversation.account_id, user_id: @user.id)&.administrator? || false
  end

  def idle?
    minutes = self.class.idle_minutes(@conversation.account)
    return false if minutes.nil? || @conversation.waiting_since.blank?

    @conversation.waiting_since <= minutes.minutes.ago
  end

  private

  # Nobody of the team holds it: whoever comes takes it, or the rule does not apply to them.
  def free?
    !(enabled? && @user.is_a?(User)) || @conversation.assignee_id.blank? || waiting_to_be_taken?
  end
end
