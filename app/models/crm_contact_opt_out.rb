# == Schema Information
#
# Table name: crm_contact_opt_outs
#
#  id                :bigint           not null, primary key
#  keyword           :string(60)
#  reason            :string(20)       not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#  contact_id        :bigint           not null
#  created_by_id     :bigint
#  source_message_id :bigint
#
# Indexes
#
#  index_crm_contact_opt_outs_on_account_id_and_contact_id  (account_id,contact_id) UNIQUE
#  index_crm_contact_opt_outs_on_contact_id                 (contact_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (source_message_id => messages.id) ON DELETE => nullify
#

# A contact that must not receive automated messages (follow-ups, AI agents,
# campaigns: anything sent through Crm::Outbound). Human agents can still
# reply. Reasons: `keyword` (the customer sent an exit keyword), `manual` (an
# agent marked it in the dashboard) or `api` (marked with an API token).
#
#   CrmContactOptOut.opted_out?(contact)                     # => true / false
#   CrmContactOptOut.mark!(contact, reason: 'manual', created_by: user)
#   CrmContactOptOut.remove!(contact)
class CrmContactOptOut < ApplicationRecord
  REASONS = %w[keyword manual api].freeze

  belongs_to :account
  belongs_to :contact
  belongs_to :source_message, class_name: 'Message', optional: true
  belongs_to :created_by, class_name: 'User', optional: true

  validates :reason, inclusion: { in: REASONS }
  validates :keyword, length: { maximum: 60 }
  validates :contact_id, uniqueness: { scope: :account_id }
  validate :contact_in_account

  class << self
    def opted_out?(contact)
      contact_id = contact.is_a?(Contact) ? contact.id : contact
      return false if contact_id.blank?

      exists?(contact_id: contact_id)
    end

    # Marks the contact (once). Returns the opt-out, the existing one when the
    # contact was already marked; check `previously_new_record?` to tell.
    def mark!(contact, reason:, keyword: nil, source_message: nil, created_by: nil)
      existing = find_by(account_id: contact.account_id, contact_id: contact.id)
      return existing if existing

      create!(
        account_id: contact.account_id, contact: contact, reason: reason, keyword: keyword,
        source_message: source_message, created_by: created_by.is_a?(User) ? created_by : nil
      )
    rescue ActiveRecord::RecordNotUnique
      find_by!(account_id: contact.account_id, contact_id: contact.id)
    end

    # Removes the mark. Returns true when there was one.
    def remove!(contact)
      where(account_id: contact.account_id, contact_id: contact.id).delete_all.positive?
    end
  end

  private

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, I18n.t('crm_send_stop.errors.contact_not_in_account'))
  end
end
