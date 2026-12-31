# One published configuration of an AI agent (see Crm::AiAgents::Versions),
# kept so an administrator can see what changed and go back to it.
class CrmAiAgentVersion < ApplicationRecord
  # initial: how the agent was before its first recorded change. article_replaced: an administrator
  # turned on the new version of an article the agent had chosen (CrmAiAgent.replace_knowledge_item).
  # file_converted: a file the agent had chosen became articles (CrmAiAgent.replace_knowledge_file).
  SOURCES = %w[initial created published edited restored suggestion article_replaced account_ai file_converted].freeze

  belongs_to :crm_ai_agent
  belongs_to :user, optional: true
  # The external AI that published it, when it was not a person.
  belongs_to :mcp_access, class_name: 'CrmAiMcpAccess', optional: true

  validates :source, inclusion: { in: SOURCES }
  validates :number, uniqueness: { scope: :crm_ai_agent_id }

  scope :newest_first, -> { order(number: :desc) }

  # Fields that are different from another version.
  def changes_from(other)
    Crm::AiAgents::Config.changed_fields(other&.config, config)
  end
end
