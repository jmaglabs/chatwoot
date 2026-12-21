# The AI agent in charge of a conversation (see CrmAiAgent.for_conversation):
# the one the router of the inbox chose, with the subject it recognized, or the
# one an agent passed it to. Removed when the conversation is resolved, so the
# next contact starts from the beginning again.
#
# passed_on_purpose: an agent passed the conversation, so the router leaves it
# there, until a person takes it (CrmAiHandoff#release!) or it is resolved.
# == Schema Information
#
# Table name: crm_ai_conversation_agents
#
#  id                      :bigint           not null, primary key
#  passed_on_purpose       :boolean          default(FALSE), not null
#  created_at              :datetime         not null
#  updated_at              :datetime         not null
#  account_id              :bigint           not null
#  conversation_id         :bigint           not null
#  crm_ai_agent_id         :bigint           not null
#  crm_ai_router_intent_id :bigint
#  routed_from_agent_id    :bigint
#
# Indexes
#
#  index_crm_ai_conversation_agents_on_conversation_id          (conversation_id) UNIQUE
#  index_crm_ai_conversation_agents_on_crm_ai_agent_id          (crm_ai_agent_id)
#  index_crm_ai_conversation_agents_on_crm_ai_router_intent_id  (crm_ai_router_intent_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => cascade
#  fk_rails_...  (crm_ai_router_intent_id => crm_ai_router_intents.id) ON DELETE => nullify
#
class CrmAiConversationAgent < ApplicationRecord
  belongs_to :account
  belongs_to :conversation
  belongs_to :crm_ai_agent
  belongs_to :crm_ai_router_intent, optional: true

  def self.assign!(conversation, agent, from: nil, intent: nil, on_purpose: false)
    row = find_or_initialize_by(conversation_id: conversation.id)
    row.update!(account_id: conversation.account_id, crm_ai_agent: agent, routed_from_agent_id: from&.id, crm_ai_router_intent: intent,
                passed_on_purpose: on_purpose)
    row
  end
end
