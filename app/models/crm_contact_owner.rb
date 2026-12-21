# The seller who owns a contact: one person of the account per contact. Admins
# set and remove it (contact panel); the Atendimento page shows it. Nothing
# changes for the customer. A person who left the account no longer counts as
# owner (see .current), and the row goes away with the contact.
# == Schema Information
#
# Table name: crm_contact_owners
#
#  id             :bigint           not null, primary key
#  created_at     :datetime         not null
#  updated_at     :datetime         not null
#  account_id     :bigint           not null
#  assigned_by_id :bigint
#  contact_id     :bigint           not null
#  user_id        :bigint           not null
#
# Indexes
#
#  index_crm_contact_owners_on_account_and_user  (account_id,user_id)
#  index_crm_contact_owners_on_contact_id        (contact_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (assigned_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
class CrmContactOwner < ApplicationRecord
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
