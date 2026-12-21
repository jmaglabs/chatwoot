# One published configuration of an AI agent (see Crm::AiAgents::Versions),
# kept so an administrator can see what changed and go back to it.
# == Schema Information
#
# Table name: crm_ai_agent_versions
#
#  id              :bigint           not null, primary key
#  config          :jsonb            not null
#  number          :integer          not null
#  source          :string(20)       not null
#  created_at      :datetime         not null
#  crm_ai_agent_id :bigint           not null
#  mcp_access_id   :bigint
#  user_id         :bigint
#
# Indexes
#
#  index_crm_ai_agent_versions_on_crm_ai_agent_id_and_number  (crm_ai_agent_id,number) UNIQUE
#  index_crm_ai_agent_versions_on_user_id                     (user_id)
#
# Foreign Keys
#
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => cascade
#  fk_rails_...  (mcp_access_id => crm_ai_mcp_accesses.id) ON DELETE => nullify
#  fk_rails_...  (user_id => users.id) ON DELETE => nullify
#
class CrmAiAgentVersion < ApplicationRecord
  # initial: how the agent was before its first recorded change. article_replaced: an administrator
  # turned on the new version of an article the agent had chosen (CrmAiAgent.replace_knowledge_item).
  SOURCES = %w[initial created published edited restored suggestion article_replaced].freeze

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
