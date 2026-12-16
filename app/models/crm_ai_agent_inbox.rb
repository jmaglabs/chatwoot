# Inbox where an AI agent answers. An inbox can have several agents, but at
# most one triage agent (the one that answers first and routes).
class CrmAiAgentInbox < ApplicationRecord
  belongs_to :crm_ai_agent
  belongs_to :inbox

  validates :inbox_id, uniqueness: { scope: :crm_ai_agent_id }
  validate :same_account
  validate :one_triage_per_inbox

  private

  def same_account
    errors.add(:inbox_id, CrmAiAgent.error_text(:invalid_inbox)) if inbox && crm_ai_agent && inbox.account_id != crm_ai_agent.account_id
  end

  def one_triage_per_inbox
    return unless crm_ai_agent&.triage?

    taken = self.class.joins(:crm_ai_agent).where(inbox_id: inbox_id, crm_ai_agents: { role: 'triage' })
                .where.not(crm_ai_agent_id: crm_ai_agent_id).exists?
    errors.add(:inbox_id, CrmAiAgent.error_text(:triage_taken)) if taken
  end
end
