# CRM AI agents: answer customers in chosen inboxes and hand the conversation
# to a human when needed. See CrmAiAgent, Crm::AiAgents::Responder.
module Crm::AiAgents
  MESSAGE_SOURCE_PREFIX = 'crm-ai-agent-message-'.freeze
  NOTE_SOURCE_PREFIX = 'crm-ai-agent-handoff-'.freeze

  def self.active_for_inbox?(inbox)
    CrmAiAgent.active_for(inbox).present?
  end

  def self.message_source_id(message_id)
    "#{MESSAGE_SOURCE_PREFIX}#{message_id}"
  end
end
