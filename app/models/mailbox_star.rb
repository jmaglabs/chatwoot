# Per-user star on an email thread shown in the Webmail mailbox.
# == Schema Information
#
# Table name: mailbox_stars
#
#  id              :bigint           not null, primary key
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#  user_id         :bigint           not null
#
# Indexes
#
#  index_mailbox_stars_on_account_id_and_user_id       (account_id,user_id)
#  index_mailbox_stars_on_conversation_id              (conversation_id)
#  index_mailbox_stars_on_user_id_and_conversation_id  (user_id,conversation_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
class MailboxStar < ApplicationRecord
  belongs_to :account
  belongs_to :user
  belongs_to :conversation

  validates :conversation_id, uniqueness: { scope: :user_id }
  validate :conversation_belongs_to_account

  private

  def conversation_belongs_to_account
    return if conversation.blank? || conversation.account_id == account_id

    errors.add(:conversation, :invalid)
  end
end
