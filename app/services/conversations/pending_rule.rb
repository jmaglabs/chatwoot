# "Conversa nova nasce pendente" (account setting new_conversations_pending, off
# unless an administrator turns it on).
#   - A conversation the customer starts is born pending in every inbox, with or
#     without an AI or a bot. What the AI, a bot or an automation sends keeps it
#     pending, also when the AI passes it to the team: it waits for a person and
#     the AI stays quiet there (CrmAiHandoff).
#   - A person answers the customer only after taking the conversation
#     (Conversations::ReplyRule). Taking it, or a person assigning it to someone,
#     opens it in the same save (PendingRuleHandler). An assignment made by the
#     system does not count as taking it.
#   - Once open it never goes back to pending. The only way back is a resolved
#     conversation in which the customer writes again: it starts over, with
#     nobody assigned. One imported snoozed from another system, with nobody
#     assigned, starts the same way when the customer writes. And one the AI or
#     the system had opened, that no person took or answered, may be given back
#     to the AI (Crm::AiAgents::GiveBack.taken?).
#   - A conversation a person of the team starts is born open, with that person.
#
# WhatsApp groups, emails (Webmail) and phone calls (Ligações) have pages of
# their own, without "Assumir", and stay as they were.
module Conversations::PendingRule
  # The status filter of the lists that shows what the team has to look at.
  ACTIVE_FILTER = 'active'.freeze
  ACTIVE_STATUSES = %w[open pending].freeze
  OWN_PAGE_CHANNEL_TYPES = (Conversations::ChannelRule::EMAIL_CHANNEL_TYPES + Conversations::ChannelRule::PHONE_CHANNEL_TYPES).freeze

  module_function

  def enabled?(account)
    ActiveModel::Type::Boolean.new.cast(account.new_conversations_pending) == true
  end

  def applies_to?(conversation)
    enabled?(conversation.account) && !conversation.group_chat? && applies_to_inbox?(conversation.inbox)
  end

  def applies_to_inbox?(inbox)
    enabled?(inbox.account) && OWN_PAGE_CHANNEL_TYPES.exclude?(inbox.channel_type)
  end

  # Only a person who takes it answers and opens this conversation.
  def waiting_to_be_taken?(conversation)
    conversation.pending? && applies_to?(conversation)
  end

  # Why the conversation cannot go to this status (:no_return or
  # :take_before_snooze); nil when it can.
  def status_refusal(conversation, status)
    current = conversation.status_in_database
    return if status == current || !applies_to?(conversation)
    return :no_return if status == 'pending'

    :take_before_snooze if status == 'snoozed' && current == 'pending'
  end

  # The AI or the bot already passed it on: they stay quiet while it waits.
  def passed_to_team?(conversation)
    waiting_to_be_taken?(conversation) && CrmAiHandoff.paused_for?(conversation)
  end

  # Nothing answers the customer there until a person takes it.
  def needs_person?(conversation)
    return false unless waiting_to_be_taken?(conversation)

    !conversation.inbox.bot_answers?(conversation.contact) || CrmAiHandoff.paused_for?(conversation)
  end

  # What a person does in the dashboard or with their access token, less what
  # an automation, a flow or the AI does meanwhile.
  def person_acting?
    Current.user.is_a?(User) && Current.executed_by.nil?
  end

  # The statuses of the conversations the team has to look at.
  def team_statuses(account)
    enabled?(account) ? ACTIVE_STATUSES : %w[open]
  end

  # The statuses of a list filter ("Abertas e pendentes" shows two).
  def statuses_of(filter)
    filter == ACTIVE_FILTER ? ACTIVE_STATUSES : filter
  end
end
