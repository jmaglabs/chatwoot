# Inbox answered by a router. An inbox has at most one, and while it has one the
# agents linked directly to it are ignored. Who changed it stays in the audit log.
# == Schema Information
#
# Table name: crm_ai_router_inboxes
#
#  id               :bigint           not null, primary key
#  created_at       :datetime         not null
#  updated_at       :datetime         not null
#  crm_ai_router_id :bigint           not null
#  inbox_id         :bigint           not null
#
# Indexes
#
#  index_crm_ai_router_inboxes_on_crm_ai_router_id  (crm_ai_router_id)
#  index_crm_ai_router_inboxes_on_inbox_id          (inbox_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (crm_ai_router_id => crm_ai_routers.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
class CrmAiRouterInbox < ApplicationRecord
  audited associated_with: :account, only: %i[crm_ai_router_id inbox_id]

  belongs_to :crm_ai_router
  belongs_to :inbox

  validates :inbox_id, uniqueness: true
  validate :same_account
  validate :no_external_bot, on: :create

  after_destroy_commit -> { inbox&.release_bot_conversations_later }

  delegate :account, to: :inbox, allow_nil: true

  private

  def same_account
    errors.add(:inbox_id, CrmAiAgent.error_text(:invalid_inbox)) if inbox && crm_ai_router && inbox.account_id != crm_ai_router.account_id
  end

  def no_external_bot
    provider = inbox&.conflicting_bot_provider(:crm_ai_agents)
    return unless provider

    errors.add(:inbox_id, I18n.t('errors.inboxes.bot_provider_conflict', current_provider: provider,
                                                                         requested_provider: I18n.t('errors.inboxes.crm_ai_agents_provider')))
  end
end
