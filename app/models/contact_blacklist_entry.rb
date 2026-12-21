# A person the account must not send anything to: by hand, by automation, by
# email or by phone call. Stronger than `CrmContactOptOut` (only automated
# messages) and unrelated to `Contact#blocked` (the messages of the contact are
# muted). Ask and change it through `ContactBlacklist`, never here.
#
# contact is nil after the contact is deleted: the identities still block the
# same person when created again.
class ContactBlacklistEntry < ApplicationRecord
  REASON_LIMIT = 500

  belongs_to :account
  belongs_to :contact, optional: true
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :identities, class_name: 'ContactBlacklistIdentity', dependent: :delete_all, inverse_of: :entry

  validates :reason, length: { maximum: REASON_LIMIT }
  validates :contact_id, uniqueness: true, allow_nil: true
  validate :contact_in_account

  private

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, I18n.t('contact_blacklist.errors.contact_not_in_account'))
  end
end
