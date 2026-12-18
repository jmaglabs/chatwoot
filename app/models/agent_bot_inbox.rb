# == Schema Information
#
# Table name: agent_bot_inboxes
#
#  id           :bigint           not null, primary key
#  status       :integer          default("active")
#  created_at   :datetime         not null
#  updated_at   :datetime         not null
#  account_id   :integer
#  agent_bot_id :integer
#  inbox_id     :integer
#

class AgentBotInbox < ApplicationRecord
  validates :inbox_id, presence: true
  validates :agent_bot_id, presence: true
  validate :ensure_exclusive_bot_provider, if: :active?
  validate :ensure_external_bot
  before_validation :ensure_account_id

  belongs_to :inbox
  belongs_to :agent_bot
  belongs_to :account
  enum :status, { active: 0, inactive: 1 }

  after_destroy_commit -> { inbox&.release_bot_conversations_later }

  private

  def ensure_exclusive_bot_provider
    provider = inbox&.conflicting_bot_provider(:agent_bot)
    errors.add(:base, I18n.t('errors.inboxes.bot_provider_conflict', current_provider: provider, requested_provider: 'Agent Bot')) if provider
  end

  # The hidden bots of internal AI agents only sign their messages; they are
  # never connected to an inbox as an external bot.
  def ensure_external_bot
    errors.add(:agent_bot_id, I18n.t('errors.inboxes.internal_bot_not_allowed')) if agent_bot&.crm_ai_agent?
  end

  def ensure_account_id
    self.account_id = inbox&.account_id
  end
end
