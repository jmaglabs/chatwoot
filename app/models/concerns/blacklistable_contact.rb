# Keeps the blacklist (ContactBlacklist) aware of the addresses of its contacts,
# and still blocking the person after the contact is deleted.
module BlacklistableContact
  extend ActiveSupport::Concern

  included do
    before_destroy :keep_in_blacklist
    after_save :sync_blacklist, if: -> { saved_change_to_email? || saved_change_to_phone_number? || saved_change_to_identifier? }
  end

  private

  def sync_blacklist
    ContactBlacklist.sync!(self)
  end

  def keep_in_blacklist
    ContactBlacklist.forget_contact!(self)
  end
end
