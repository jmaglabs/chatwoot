# An action an AI agent did in a conversation (see Crm::AiAgents::Actions):
# moved the card, opened a case, started or stopped a follow-up. Feeds the AI
# report; refused calls are not recorded. Rows are never updated.
class CrmAiActionEvent < ApplicationRecord
  ACTIONS = %w[move_card open_case start_followup cancel_followup create_reminder add_label].freeze

  belongs_to :account

  validates :action, inclusion: { in: ACTIONS }

  # Records an action without ever breaking it: the action is already done.
  def self.record(agent:, conversation:, action:)
    create!(account_id: conversation.account_id, conversation_id: conversation.id, crm_ai_agent_id: agent.id, action: action)
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] action event not recorded for conversation #{conversation.id}: #{e.class}")
    nil
  end
end
