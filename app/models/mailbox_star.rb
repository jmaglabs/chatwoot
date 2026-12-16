# Per-user star on an email thread shown in the Webmail mailbox.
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
