# Something an AI agent wants to change in another system and may only do after a
# person of the team says yes (agent.action_autonomy 'ask'). The customer already
# confirmed. `arguments` are the values the tool would send; what the other
# system answers is never kept (Crm::AiTools::ApprovedAction runs it).
class CrmAiActionApproval < ApplicationRecord
  STATUSES = %w[pending running done failed refused].freeze
  # After this it is old news: it can no longer be approved.
  TTL = 48.hours

  belongs_to :account
  belongs_to :crm_ai_agent, optional: true
  belongs_to :conversation
  belongs_to :crm_ai_tool
  belongs_to :decided_by, class_name: 'User', optional: true

  validates :status, inclusion: { in: STATUSES }
  validates :label, presence: true, length: { maximum: 200 }

  scope :waiting, -> { where(status: 'pending', created_at: TTL.ago..) }

  # One request of the agent; the same one still waiting in the conversation is not repeated.
  # values: { arguments:, mcp_tool_name: } (tool.approval_request).
  def self.ask!(agent:, conversation:, tool:, values:)
    same = waiting.where(conversation_id: conversation.id, crm_ai_tool_id: tool.record.id, mcp_tool_name: values[:mcp_tool_name])
                  .where('arguments = ?::jsonb', values[:arguments].to_json)
    same.first || create!(account_id: conversation.account_id, crm_ai_agent_id: agent.id, conversation: conversation,
                          crm_ai_tool: tool.record, label: tool.label.truncate(200), **values)
  end

  def waiting?
    status == 'pending' && created_at > TTL.ago
  end
end
