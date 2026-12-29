# The seller who owns a contact: one person of the account per contact. Admins
# set and remove it (contact panel); the Atendimento page shows it. Nothing
# changes for the customer. A person who left the account no longer counts as
# owner (see .current), and the row goes away with the contact.
class CrmContactOwner < ApplicationRecord
  logs_activity only: %i[user_id], refs: -> { { contact_id: contact_id, user_id: user_id } }

  belongs_to :account
  belongs_to :contact
  belongs_to :user
  belongs_to :assigned_by, class_name: 'User', optional: true

  validates :contact_id, uniqueness: true
  validate :contact_in_account
  validate :user_in_account

  # Owners that are still people of the account.
  def self.current(account)
    where(account_id: account.id).where(user_id: AccountUser.where(account_id: account.id).select(:user_id))
  end

  private

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, I18n.t('crm_contact_owners.errors.contact_invalid'))
  end

  def user_in_account
    return if user.nil? || AccountUser.exists?(account_id: account_id, user_id: user.id)

    errors.add(:user_id, I18n.t('crm_contact_owners.errors.user_invalid'))
  end
end
