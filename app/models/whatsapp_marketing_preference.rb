# == Schema Information
#
# Table name: whatsapp_marketing_preferences
#
#  id              :bigint           not null, primary key
#  changed_at      :datetime         not null
#  opted_out       :boolean          default(FALSE), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  contact_id      :bigint           not null
#  phone_number_id :string(64)       not null
#
# Indexes
#
#  index_whatsapp_marketing_preferences_on_contact_id  (contact_id)
#  index_whatsapp_marketing_preferences_uniqueness     (account_id,contact_id,phone_number_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => cascade
#

# What the customer chose on WhatsApp about marketing messages of one of our numbers
# (Meta's user_preferences webhook). While any number has a stop, the contact gets no
# campaign; follow-ups, AI answers and human messages go on. Only Meta changes it, and it
# never touches CrmContactOptOut (marked by the team or by an exit keyword).
#
#   WhatsappMarketingPreference.opted_out?(contact) # => true / false
class WhatsappMarketingPreference < ApplicationRecord
  belongs_to :account
  belongs_to :contact

  validates :phone_number_id, presence: true, length: { maximum: 64 }

  scope :opted_out, -> { where(opted_out: true) }

  class << self
    def opted_out?(contact)
      contact_id = contact.is_a?(Contact) ? contact.id : contact
      contact_id.present? && opted_out.exists?(contact_id: contact_id)
    end

    # Returns true when the choice changed. Meta can send an event again or late: the newest one wins.
    def record!(contact:, phone_number_id:, opted_out:, changed_at:)
      preference = create_or_find_by!(account_id: contact.account_id, contact_id: contact.id, phone_number_id: phone_number_id.to_s) do |row|
        row.changed_at = Time.zone.at(0)
      end
      preference.with_lock do
        next false if preference.changed_at > changed_at

        preference.update!(opted_out: opted_out, changed_at: changed_at)
        preference.opted_out_previously_changed?
      end
    end

    # Keeps, for each number, the latest choice of the two contacts.
    def merge!(from:, into:)
      where(contact_id: from.id).find_each do |preference|
        record!(contact: into, phone_number_id: preference.phone_number_id, opted_out: preference.opted_out, changed_at: preference.changed_at)
      end
    end
  end
end
