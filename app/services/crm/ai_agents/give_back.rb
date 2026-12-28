# What decides how a person gives a conversation back to the AI, in one place
# for the server (AiHandoffsController#resolve) and for the screens, which only
# read the answer (needs_guidance, can_give_back, customer_waiting).
#
# needs_guidance: the AI asked the team something or was left with a doubt, so
# it only comes back with an orientation (Crm::AiAgents::Guidance). That is any
# handoff keeping it quiet that shows what it could not answer (PendingQuestion,
# whatever the reason: a customer who asked for a person may also have asked
# something the AI did not know) or whose reason is a request of the AI, or a
# case it opened that still waits for the team. Otherwise (a person took over,
# spam or a robot was suspected, the AI was unavailable...) it may also be given back directly.
#
# taken: under "Conversa nova nasce pendente" a conversation a person took or
# answered never goes back to pending, so it does not go back to the AI either.
# An open one where the AI still waits for someone (an alert nobody attended,
# nobody assigned, no answer of a person) was opened by the AI or the system, as
# before the rule: it may go back. With nothing answering in the inbox any more,
# giving back only closes the alert.
#
# customer_waiting: nothing answered the last message of the customer. Giving
# back directly sends nothing, so the person is warned before leaving them so.
module Crm::AiAgents::GiveBack
  # The AI asked the team for something, even when no question was kept.
  DOUBT_REASONS = %w[requested_by_ai case_escalated tool_failed].freeze
  # Fixed texts that tell the customer to wait: they answer nothing.
  NOT_ANSWERS = [Crm::AiAgents::HANDOFF_SOURCE, Crm::AiAgents::ROUTER_SOURCE, Crm::AiAgents::CLOSED_SOURCE].freeze

  # Same as Message#human_response?.
  PERSON_WROTE = <<~SQL.squish.freeze
    (messages.sender_type = 'User' OR (messages.content_attributes #>> '{}')::jsonb ->> 'external_echo' = 'true')
    AND COALESCE((messages.content_attributes #>> '{}')::jsonb ->> 'automation_rule_id', '') = ''
    AND COALESCE((messages.content_attributes #>> '{}')::jsonb ->> 'crm_outbound_id', '') = ''
    AND COALESCE(messages.additional_attributes ->> 'campaign_id', '') = ''
  SQL

  module_function

  def taken?(conversation)
    return false unless conversation.open? || conversation.snoozed?
    return false unless Conversations::PendingRule.applies_to?(conversation) && conversation.inbox.active_bot?

    conversation.snoozed? || with_person?(conversation)
  end

  def with_person?(conversation)
    conversation.assignee_id.present? || !only_alerts?(conversation) || person_answered?(conversation)
  end

  # Who takes a conversation attends its alerts (CrmAiHandoff.attend!), also when they leave it later.
  def only_alerts?(conversation)
    CrmAiHandoff.paused.where(conversation_id: conversation.id).distinct.pluck(:status) == ['open']
  end

  # Someone of the team wrote to the customer, here or from the phone, since the AI last had the conversation.
  def person_answered?(conversation)
    given_back_at = CrmAiHandoff.where(conversation_id: conversation.id).maximum(:released_at)
    messages = conversation.messages.outgoing.not_forwarded.where(private: false).where.not(status: :failed)
    messages = messages.where('messages.created_at > ?', given_back_at) if given_back_at
    messages.reorder(nil).merge(MacroRun.not_sent_by_run).where(PERSON_WROTE).exists?
  end

  def needs_guidance?(conversation)
    needs_guidance_ids(conversation.account, [conversation.id]).any?
  end

  # The conversations, among these, where the AI waits for an orientation. Two queries, whatever the size of the list.
  def needs_guidance_ids(account, conversation_ids)
    handoffs = CrmAiHandoff.paused.where(conversation_id: conversation_ids).select { |handoff| doubt?(handoff) }
    (handoffs.map(&:conversation_id) + waiting_case_ids(account, conversation_ids)).to_set
  end

  def doubt?(handoff)
    DOUBT_REASONS.include?(handoff.reason) || Crm::AiAgents::PendingQuestion.for_handoff(handoff).present?
  end

  # A case waiting for its message or for the customer asks nothing of the team now.
  def waiting_case_ids(account, conversation_ids)
    return [] unless AccountModules.enabled?(account, :support_cases)

    cases = SupportCase.open.where(conversation_id: conversation_ids)
    cases.where(waiting_on: nil).or(cases.where.not(attention: nil)).pluck(:conversation_id)
  end

  def customer_waiting?(conversation)
    return false if conversation.resolved?

    last_id = conversation.messages.incoming.where(private: false).maximum(:id)
    return false if last_id.nil?

    fixed_texts = CrmOutboundMessage.where(conversation_id: conversation.id, source_type: NOT_ANSWERS).where.not(message_id: nil)
    conversation.messages.outgoing.where(private: false).where.not(status: :failed).where('messages.id > ?', last_id)
                .where.not(id: fixed_texts.select(:message_id)).none?
  end
end
