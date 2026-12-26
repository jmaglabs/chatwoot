# Who answers the customer in a conversation (account setting
# reply_only_assignee, on unless an administrator turns it off).
#   - Nobody assigned: only the AI (and automations) answer, until a person
#     takes the conversation ("Assumir").
#   - Someone assigned: only that person, and the people who also answer it
#     ("Também atendem", ConversationCoAssignee), answer. To let someone else
#     answer, one of them or an administrator passes the conversation on or
#     adds that person.
#   - assignee_idle_minutes (15, 30, 60 or 120; off when blank): once the
#     customer has waited that long for an answer, anyone who can take
#     conversations takes it for themselves (Conversations::IdleTakeover).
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

  # The assignee or a person who also answers it ("Também atendem"); both
  # answer the customer and pass the conversation on.
  def assignee?
    return false unless @user.is_a?(User) && @conversation.assignee_id.present?

    @conversation.assignee_id == @user.id || co_assignee?
  end

  def co_assignee?
    ConversationCoAssignee.exists?(conversation_id: @conversation.id, user_id: @user.id)
  end

  # The assignee changes only through the assignee or an administrator, or
  # by a person taking an idle conversation for themselves.
  def can_change_assignee?(new_assignee_id)
    return true if !(enabled? && @user.is_a?(User)) || waiting_to_be_taken?
    return true if @conversation.assignee_id.blank? || assignee? || administrator?

    idle_takeover?(new_assignee_id)
  end

  def idle_takeover?(new_assignee_id)
    new_assignee_id.to_i == @user.id && @conversation.assignee_id.present? && !waiting_to_be_taken? && !assignee? && idle?
  end

  # A person still has to take it (Conversations::PendingRule).
  def waiting_to_be_taken?
    @user.is_a?(User) && Conversations::PendingRule.waiting_to_be_taken?(@conversation)
  end

  def idle?
    minutes = self.class.idle_minutes(@conversation.account)
    return false if minutes.nil? || @conversation.waiting_since.blank?

    @conversation.waiting_since <= minutes.minutes.ago
  end

  private

  def administrator?
    AccountUser.find_by(account_id: @conversation.account_id, user_id: @user.id)&.administrator? || false
  end
end
