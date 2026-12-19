# Inbox where an AI agent answers. An inbox can have several agents, but at
# most one triage agent (the one that answers first and routes). An inbox
# that uses an external bot (Agent Bot or Dialogflow) takes no internal agent:
# each inbox uses one mode or the other, never both. Who linked or unlinked an
# agent stays in the audit log.
class CrmAiAgentInbox < ApplicationRecord
  audited associated_with: :account, only: %i[crm_ai_agent_id inbox_id]

  belongs_to :crm_ai_agent
  belongs_to :inbox

  validates :inbox_id, uniqueness: { scope: :crm_ai_agent_id }
  validate :same_account
  validate :one_triage_per_inbox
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

  def one_triage_per_inbox
    return unless crm_ai_agent&.triage?

    taken = self.class.joins(:crm_ai_agent).where(inbox_id: inbox_id, crm_ai_agents: { role: 'triage' })
                .where.not(crm_ai_agent_id: crm_ai_agent_id).exists?
    errors.add(:inbox_id, CrmAiAgent.error_text(:triage_taken)) if taken
  end
end
