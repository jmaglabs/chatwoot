# Link from one AI agent to another of the same account: the agent may pass a
# conversation to the target (triage -> finance, for example).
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
