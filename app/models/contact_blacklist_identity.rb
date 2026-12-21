# One address (phone, email, id in a channel) of a person in the blacklist, only
# as a keyed hash: enough to recognize the address, not to read it.
# See ContactBlacklist::Fingerprints.
# == Schema Information
#
# Table name: contact_blacklist_identities
#
#  id                         :bigint           not null, primary key
#  digest                     :string(64)       not null
#  account_id                 :bigint           not null
#  contact_blacklist_entry_id :bigint           not null
#
# Indexes
#
#  index_contact_blacklist_identities_on_account_id_and_digest  (account_id,digest)
#  index_contact_blacklist_identities_on_entry_and_digest       (contact_blacklist_entry_id,digest) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_blacklist_entry_id => contact_blacklist_entries.id) ON DELETE => cascade
#
class ContactBlacklistIdentity < ApplicationRecord
  belongs_to :account
  belongs_to :entry, class_name: 'ContactBlacklistEntry', foreign_key: :contact_blacklist_entry_id, inverse_of: :identities
end
