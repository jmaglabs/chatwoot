# Inbox where a chatbot answers. An inbox can have several chatbots (their
# triggers choose one) and also internal AI agents, but never an external bot.
# == Schema Information
#
# Table name: crm_chatbot_inboxes
#
#  id         :bigint           not null, primary key
#  created_at :datetime         not null
#  updated_at :datetime         not null
#  chatbot_id :bigint           not null
#  inbox_id   :bigint           not null
#
# Indexes
#
#  index_crm_chatbot_inboxes_on_chatbot_id_and_inbox_id  (chatbot_id,inbox_id) UNIQUE
#  index_crm_chatbot_inboxes_on_inbox_id                 (inbox_id)
#
# Foreign Keys
#
#  fk_rails_...  (chatbot_id => crm_chatbots.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#
class CrmChatbotInbox < ApplicationRecord
  audited associated_with: :account, only: %i[chatbot_id inbox_id]

  belongs_to :chatbot, class_name: 'CrmChatbot', inverse_of: :chatbot_inboxes
  belongs_to :inbox

  validates :inbox_id, uniqueness: { scope: :chatbot_id }
  validate :same_account
  validate :no_external_bot, on: :create

  after_destroy_commit :release_conversations

  delegate :account, to: :inbox, allow_nil: true

  private

  def same_account
    errors.add(:inbox_id, I18n.t('crm_chatbots.errors.invalid_inbox')) if inbox && chatbot && inbox.account_id != chatbot.account_id
  end

  def no_external_bot
    provider = inbox&.conflicting_bot_provider(:chatbot)
    return unless provider

    errors.add(:inbox_id, I18n.t('errors.inboxes.bot_provider_conflict', current_provider: provider,
                                                                         requested_provider: I18n.t('errors.inboxes.chatbot_provider')))
  end

  def release_conversations
    chatbot&.stop_runs!('chatbot_left_inbox', inbox_id: inbox_id) unless destroyed_by_association
    inbox&.release_bot_conversations_later
  end
end
