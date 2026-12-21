# An action an AI agent did in a conversation (see Crm::AiAgents::Actions):
# moved the card, opened a case, started or stopped a follow-up. Feeds the AI
# report; refused calls are not recorded. Rows are never updated.
# == Schema Information
#
# Table name: crm_ai_action_events
#
#  id              :bigint           not null, primary key
#  action          :string(30)       not null
#  created_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint
#  crm_ai_agent_id :bigint
#
# Indexes
#
#  index_crm_ai_action_events_on_account_id_and_created_at  (account_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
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
