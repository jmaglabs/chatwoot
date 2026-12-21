# Inbox where an AI agent answers, chosen in the settings of the inbox: one agent
# or a router (CrmAiRouterInbox). Where more than one is linked, from before that
# choice, the oldest answers first. An inbox that uses an external bot (Agent Bot or Dialogflow) takes no internal agent:
# each inbox uses one mode or the other, never both. Who linked or unlinked an
# agent stays in the audit log.
# == Schema Information
#
# Table name: crm_ai_agent_inboxes
#
#  id              :bigint           not null, primary key
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  crm_ai_agent_id :bigint           not null
#  inbox_id        :bigint           not null
#
# Indexes
#
#  index_crm_ai_agent_inboxes_on_agent_and_inbox  (crm_ai_agent_id,inbox_id) UNIQUE
#  index_crm_ai_agent_inboxes_on_crm_ai_agent_id  (crm_ai_agent_id)
#  index_crm_ai_agent_inboxes_on_inbox_id         (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (crm_ai_agent_id => crm_ai_agents.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
class CrmAiAgentInbox < ApplicationRecord
  audited associated_with: :account, only: %i[crm_ai_agent_id inbox_id]

  belongs_to :crm_ai_agent
  belongs_to :inbox

  validates :inbox_id, uniqueness: { scope: :crm_ai_agent_id }
  validate :same_account
  validate :no_external_bot, on: :create

  after_destroy_commit -> { inbox&.release_bot_conversations_later }

  delegate :account, to: :inbox, allow_nil: true

  private

  def same_account
    errors.add(:inbox_id, CrmAiAgent.error_text(:invalid_inbox)) if inbox && crm_ai_agent && inbox.account_id != crm_ai_agent.account_id
  end

  def no_external_bot
    provider = inbox&.conflicting_bot_provider(:crm_ai_agents)
    return unless provider

    errors.add(:inbox_id, I18n.t('errors.inboxes.bot_provider_conflict', current_provider: provider,
                                                                         requested_provider: I18n.t('errors.inboxes.crm_ai_agents_provider')))
  end
end
