# == Schema Information
#
# Table name: crm_contact_ai_blocks
#
#  id            :bigint           not null, primary key
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  contact_id    :bigint           not null
#  created_by_id :bigint
#
# Indexes
#
#  index_crm_contact_ai_blocks_on_account_id_and_contact_id  (account_id,contact_id) UNIQUE
#  index_crm_contact_ai_blocks_on_contact_id                 (contact_id)
#  index_crm_contact_ai_blocks_on_created_by_id              (created_by_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#

# A contact the AI never answers, in any inbox: no reply of the AI agent, no
# voice AI on calls, no AI reading of follow-up replies, no FAQ pilot. The
# conversation goes to the team as needing a person. Tools that only help the
# team (reply suggestion, summary, transcription) keep working.
#
#   CrmContactAiBlock.blocked?(contact)                  # => true / false
#   CrmContactAiBlock.block!(contact, created_by: user)
#   CrmContactAiBlock.unblock!(contact)
class CrmContactAiBlock < ApplicationRecord
  CODE = 'contact_ai_blocked'.freeze

  belongs_to :account
  belongs_to :contact
  belongs_to :created_by, class_name: 'User', optional: true

  validates :contact_id, uniqueness: { scope: :account_id }
  validate :contact_in_account

  class << self
    def blocked?(contact)
      contact_id = contact.is_a?(Contact) ? contact.id : contact
      return false if contact_id.blank?

      exists?(contact_id: contact_id)
    end

    # Blocks the contact (once). Returns the block, the existing one when the
    # contact was already blocked; check `previously_new_record?` to tell.
    def block!(contact, created_by: nil)
      existing = find_by(account_id: contact.account_id, contact_id: contact.id)
      return existing if existing

      block = create!(account_id: contact.account_id, contact: contact, created_by: created_by.is_a?(User) ? created_by : nil)
      Crm::AiAgents::ContactAiBlockRelease.new(contact).perform
      dispatch_change(contact, true)
      block
    rescue ActiveRecord::RecordNotUnique
      find_by!(account_id: contact.account_id, contact_id: contact.id)
    end

    # Removes the block. Returns true when there was one.
    def unblock!(contact)
      removed = where(account_id: contact.account_id, contact_id: contact.id).delete_all.positive?
      dispatch_change(contact, false) if removed
      removed
    end

    private

    # contact_updated (account webhooks, live screens) with changed_attributes ai_blocked.
    def dispatch_change(contact, blocked)
      changes = { 'ai_blocked' => [!blocked, blocked] }
      Rails.configuration.dispatcher.dispatch(Events::Types::CONTACT_UPDATED, Time.zone.now, contact: contact, changed_attributes: changes)
    end
  end

  private

  def contact_in_account
    return if contact.nil? || contact.account_id == account_id

    errors.add(:contact_id, I18n.t('crm_send_stop.errors.contact_not_in_account'))
  end
end
