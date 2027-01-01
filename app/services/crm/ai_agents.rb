# CRM AI agents: answer customers in chosen inboxes and hand the conversation
# to a human when needed. See CrmAiAgent, Crm::AiAgents::Responder.
#
# Every message the AI sends to the customer goes through Crm::Outbound
# (source_id = the customer message it answers), so the inbox safety brakes
# (CrmSendGuard) and the bubble size apply to it. AI answers use source_type
# ai_agent and are dropped at delivery when a human took the conversation; the
# configured handoff message uses ai_handoff, so it still reaches the customer.
module Crm::AiAgents
  NOTE_SOURCE_PREFIX = 'crm-ai-agent-handoff-'.freeze
  OUTBOUND_SOURCE = 'ai_agent'.freeze
  HANDOFF_SOURCE = 'ai_handoff'.freeze
  OUTBOUND_SOURCES = [OUTBOUND_SOURCE, HANDOFF_SOURCE].freeze
  # The fixed text of a router when the agent changes. Not an answer: it does
  # not mark the customer message as answered.
  ROUTER_SOURCE = 'ai_router'.freeze
  # The message of an agent out of its hours (Crm::AiAgents::OutOfHours). Not an answer either.
  CLOSED_SOURCE = 'ai_closed'.freeze
  # What no longer goes out when a person takes the conversation.
  WAITING_SOURCES = [OUTBOUND_SOURCE, ROUTER_SOURCE, CLOSED_SOURCE].freeze
  HUMAN_TOOK_OVER = 'human_took_over'.freeze
  TURNED_OFF = 'ai_turned_off'.freeze

  def self.active_for_inbox?(inbox)
    CrmAiAgent.active_for(inbox).present?
  end

  # The team marked the contact of this conversation so that the AI never answers it (CrmContactAiBlock).
  # A WhatsApp group counts the same: the AI never answers a group by itself.
  def self.contact_ai_blocked?(conversation)
    conversation.present? && (conversation.group_chat? || CrmContactAiBlock.blocked?(conversation.contact_id))
  end

  # AI rows of a conversation, answers and handoff messages (sent or still
  # waiting count as answered).
  def self.outbound_rows(conversation)
    CrmOutboundMessage.where(conversation_id: conversation.id, source_type: OUTBOUND_SOURCES)
  end

  # True when the customer message already has an AI answer, sent or queued.
  def self.answered?(conversation, message_id)
    outbound_rows(conversation).counting.exists?(source_id: message_id)
  end

  # Queues an AI message to the customer. Returns the queued rows.
  # handoff: true for the configured handoff message (sent even after a person
  # takes the conversation, since it announces that person).
  # machine_written: true when that message is a text of the AI (an answer always is).
  def self.send_to_customer(agent:, conversation:, content:, source_message_id:, **kind)
    Crm::Outbound.enqueue(conversation: conversation, content: content.to_s.strip,
                          source_type: kind[:handoff] ? HANDOFF_SOURCE : OUTBOUND_SOURCE,
                          source_id: source_message_id, sender: agent.agent_bot, machine_written: kind[:machine_written])
  end

  # Texts for the team are written in the language of the account.
  def self.in_account_language(account, &)
    locale = account.locale.to_s
    I18n.with_locale(I18n.locale_available?(locale) ? locale : I18n.default_locale, &)
  end

  # Leaves a private note for the team, with a text of the translations.
  def self.add_note(agent, conversation, key, **texts)
    content = in_account_language(conversation.account) { I18n.t(key, **texts) }
    Messages::MessageBuilder.new(agent.agent_bot, conversation,
                                 { content: content, private: true, message_type: :outgoing, machine_written: true }).perform
  end

  # Why a queued AI answer must not go out any more, or nil: a person is
  # assigned, the AI was paused (handoff or human reply), the conversation was
  # closed, the AI was blocked for the contact or the inbox has no AI agent any
  # more since the answer was queued.
  def self.delivery_skip_reason(conversation)
    return HUMAN_TOOK_OVER if conversation.assignee_id.present? || CrmAiHandoff.paused_for?(conversation)
    return 'conversation_closed' if conversation.resolved? || conversation.snoozed?
    return CrmContactAiBlock::CODE if contact_ai_blocked?(conversation)

    TURNED_OFF unless active_for_inbox?(conversation.inbox)
  end

  # Drops AI bubbles still waiting in the queue (a human took over or the
  # conversation was handed off). Returns how many were cancelled. The team
  # answers of a case waiting there are dropped too, and the case says why.
  def self.cancel_queued(conversation)
    Crm::SupportCases.cancel_queued(conversation)
    cancelled = CrmOutboundMessage.statuses[:cancelled]
    CrmOutboundMessage.queued.where(conversation_id: conversation.id, source_type: WAITING_SOURCES)
                      .update_all(status: cancelled, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end
end
