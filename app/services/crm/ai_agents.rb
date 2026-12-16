# CRM AI agents: answer customers in chosen inboxes and hand the conversation
# to a human when needed. See CrmAiAgent, Crm::AiAgents::Responder.
#
# Every message the AI sends to the customer goes through Crm::Outbound
# (source_type ai_agent, source_id = the customer message it answers), so the
# inbox safety brakes (CrmSendGuard) and the bubble size apply to it.
module Crm::AiAgents
  NOTE_SOURCE_PREFIX = 'crm-ai-agent-handoff-'.freeze
  OUTBOUND_SOURCE = 'ai_agent'.freeze

  def self.active_for_inbox?(inbox)
    CrmAiAgent.active_for(inbox).present?
  end

  # Queued AI rows of a conversation (sent or still waiting count as answered).
  def self.outbound_rows(conversation)
    CrmOutboundMessage.where(conversation_id: conversation.id, source_type: OUTBOUND_SOURCE)
  end

  # True when the customer message already has an AI answer, sent or queued.
  def self.answered?(conversation, message_id)
    outbound_rows(conversation).counting.exists?(source_id: message_id)
  end

  # Queues an AI message to the customer. Returns the queued rows.
  def self.send_to_customer(agent:, conversation:, content:, source_message_id:)
    Crm::Outbound.enqueue(conversation: conversation, content: content.to_s.strip, source_type: OUTBOUND_SOURCE,
                          source_id: source_message_id, sender: agent.agent_bot)
  end

  # Drops AI bubbles still waiting in the queue (a human took over or the
  # conversation was handed off). Returns how many were cancelled.
  def self.cancel_queued(conversation)
    cancelled = CrmOutboundMessage.statuses[:cancelled]
    outbound_rows(conversation).queued.update_all(status: cancelled, updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
  end
end
