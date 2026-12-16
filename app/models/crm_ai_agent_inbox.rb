# Inbox where an AI agent answers. An inbox has at most one agent.
class CrmAiAgentInbox < ApplicationRecord
  belongs_to :crm_ai_agent
  belongs_to :inbox

  validates :inbox_id, uniqueness: { message: ->(*) { CrmAiAgent.error_text(:inbox_taken) } }
  validate :same_account

  private

  def same_account
    errors.add(:inbox_id, CrmAiAgent.error_text(:invalid_inbox)) if inbox && crm_ai_agent && inbox.account_id != crm_ai_agent.account_id
  end
end
