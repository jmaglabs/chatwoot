# One address (phone, email, id in a channel) of a person in the blacklist, only
# as a keyed hash: enough to recognize the address, not to read it.
# See ContactBlacklist::Fingerprints.
class ContactBlacklistIdentity < ApplicationRecord
  belongs_to :account
  belongs_to :entry, class_name: 'ContactBlacklistEntry', foreign_key: :contact_blacklist_entry_id, inverse_of: :identities
end
