# The AI agent a conversation was passed to (see CrmAiAgent.for_conversation).
# Removed when the conversation is resolved, so the next contact starts with
# the inbox triage agent again.
class CrmAiConversationAgent < ApplicationRecord
  belongs_to :account
  belongs_to :conversation
  belongs_to :crm_ai_agent

  def self.assign!(conversation, agent, from: nil)
    row = find_or_initialize_by(conversation_id: conversation.id)
    row.update!(account_id: conversation.account_id, crm_ai_agent: agent, routed_from_agent_id: from&.id)
    row
  end
end
