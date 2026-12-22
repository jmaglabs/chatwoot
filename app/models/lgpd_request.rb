# A request of the data subject (LGPD, Art. 18 and 19): confirmation that data
# exists, access, correction, anonymization or deletion, portability, who the
# data is shared with, and revocation of consent (or opposition). The full answer is due in 15 days (Art. 19, II).
# Only administrators see and edit (LgpdPolicy). `notes` is for the team's
# control (how the person asked, what was done), not for documents.
# == Schema Information
#
# Table name: lgpd_requests
#
#  id            :bigint           not null, primary key
#  closed_at     :datetime
#  due_on        :date             not null
#  kind          :string(20)       not null
#  notes         :string(1000)
#  received_on   :date             not null
#  status        :string(20)       default("open"), not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  contact_id    :bigint
#  created_by_id :bigint
#
# Indexes
#
#  index_lgpd_requests_on_account_status_due  (account_id,status,due_on)
#  index_lgpd_requests_on_contact_id          (contact_id) WHERE (contact_id IS NOT NULL)
#  index_lgpd_requests_on_created_by_id       (created_by_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#
class LgpdRequest < ApplicationRecord
  KINDS = %w[confirmation access correction anonymization portability sharing_info consent_revocation].freeze
  STATUSES = %w[open in_progress done refused].freeze
  OPEN_STATUSES = %w[open in_progress].freeze
  DEADLINE_DAYS = 15
  MAX_NOTES_LENGTH = 1000

  belongs_to :account
  belongs_to :created_by, class_name: 'User', optional: true

  validates :kind, inclusion: { in: KINDS }
  validates :status, inclusion: { in: STATUSES }
  validates :received_on, :due_on, presence: true
  validates :notes, length: { maximum: MAX_NOTES_LENGTH }
  validate :received_on_not_in_future
  validate :contact_in_account, if: :will_save_change_to_contact_id?

  before_validation :set_due_on
  before_save :set_closed_at

  scope :ordered, -> { order(Arel.sql("CASE WHEN status IN ('open', 'in_progress') THEN 0 ELSE 1 END"), :due_on, :id) }

  def open?
    OPEN_STATUSES.include?(status)
  end

  def contact
    return if contact_id.blank?

    @contact ||= Contact.find_by(account_id: account_id, id: contact_id)
  end

  def as_payload(today = Time.zone.today)
    { id: id, kind: kind, status: status, received_on: received_on&.iso8601, due_on: due_on&.iso8601,
      days_left: open? && due_on ? (due_on - today).to_i : nil, closed_at: closed_at&.to_i, notes: notes,
      contact: contact_payload, created_by: created_by && { id: created_by.id, name: created_by.available_name },
      created_at: created_at.to_i }
  end

  private

  def contact_payload
    return if contact_id.blank?

    { id: contact_id, name: contact&.name, anonymized: anonymized_contact? }
  end

  # Set by the anonymization of the contact (Lgpd::ContactAnonymizer).
  def anonymized_contact?
    contact&.additional_attributes.to_h.key?('lgpd_anonymized_at')
  end

  def set_due_on
    self.due_on = received_on + DEADLINE_DAYS.days if received_on && (due_on.blank? || will_save_change_to_received_on?)
  end

  def set_closed_at
    return unless will_save_change_to_status?

    self.closed_at = open? ? nil : Time.current
  end

  def received_on_not_in_future
    errors.add(:received_on, :invalid) if received_on && received_on > Time.zone.today + 1.day
  end

  def contact_in_account
    errors.add(:contact_id, :invalid) if contact_id.present? && contact.nil?
  end
end
