# Link from one AI agent to another of the same account: the agent may pass a
# conversation to the target (sales -> finance, for example).
# == Schema Information
#
# Table name: crm_ai_agent_routes
#
#  id              :bigint           not null, primary key
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  crm_ai_agent_id :bigint           not null
#  target_agent_id :bigint           not null
#
# Indexes
#
#  index_crm_ai_agent_routes_on_agent_and_target  (crm_ai_agent_id,target_agent_id) UNIQUE
#  index_crm_ai_agent_routes_on_crm_ai_agent_id   (crm_ai_agent_id)
#  index_crm_ai_agent_routes_on_target_agent_id   (target_agent_id)
#
# Foreign Keys
#
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => cascade
#  fk_rails_...  (target_agent_id => crm_ai_agents.id) ON DELETE => cascade
#
class CrmAiAgentRoute < ApplicationRecord
  belongs_to :crm_ai_agent
  belongs_to :target_agent, class_name: 'CrmAiAgent'

  validates :target_agent_id, uniqueness: { scope: :crm_ai_agent_id }
  validate :valid_target

  private

  def valid_target
    return if crm_ai_agent.nil? || target_agent.nil?
    return if target_agent_id != crm_ai_agent_id && target_agent.account_id == crm_ai_agent.account_id

    errors.add(:target_agent_id, CrmAiAgent.error_text(:route_invalid))
  end
end
