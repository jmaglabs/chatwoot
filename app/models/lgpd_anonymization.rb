# One anonymized contact (LGPD). Manual (an administrator on the contact page)
# or by the automatic retention of the account. Keeps who, when, the reason
# and how many records changed (counts), never the old personal data.
#
# The row stays after the work: it is the list of anonymized contacts, used to
# block a second run and to repeat the work if an old database copy comes back.
# == Schema Information
#
# Table name: lgpd_anonymizations
#
#  id              :bigint           not null, primary key
#  counts          :jsonb            not null
#  error_code      :string(60)
#  finished_at     :datetime
#  reason          :string(500)
#  source          :string(20)       default("manual"), not null
#  started_at      :datetime
#  status          :string(20)       default("pending"), not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  contact_id      :bigint           not null
#  requested_by_id :bigint
#
# Indexes
#
#  index_lgpd_anonymizations_on_account_contact  (account_id,contact_id) UNIQUE
#  index_lgpd_anonymizations_on_account_created  (account_id,created_at)
#  index_lgpd_anonymizations_on_requested_by_id  (requested_by_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (requested_by_id => users.id) ON DELETE => nullify
#
class LgpdAnonymization < ApplicationRecord
  SOURCES = %w[manual retention].freeze
  STATUSES = %w[pending running done failed].freeze
  ACTIVE_STATUSES = %w[pending running].freeze
  MAX_REASON_LENGTH = 500
  # A run older than this without finishing was cut short (deploy, crash).
  STALLED_AFTER = 2.hours

  belongs_to :account
  belongs_to :requested_by, class_name: 'User', optional: true

  validates :contact_id, presence: true, uniqueness: { scope: :account_id }
  validates :source, inclusion: { in: SOURCES }
  validates :status, inclusion: { in: STATUSES }
  validates :reason, length: { maximum: MAX_REASON_LENGTH }
  validates :reason, presence: true, if: -> { source == 'manual' }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :done, -> { where(status: 'done') }

  def active?
    ACTIVE_STATUSES.include?(status)
  end

  def stalled?
    active? && updated_at < STALLED_AFTER.ago
  end

  # A failed or stalled run can be started again; it repeats only what is left.
  def restartable?
    status == 'failed' || stalled?
  end

  def as_payload
    { id: id, contact_id: contact_id, source: source, status: stalled? ? 'failed' : status,
      reason: reason, counts: counts, error_code: error_code,
      requested_by: requested_by && { id: requested_by.id, name: requested_by.available_name },
      created_at: created_at.to_i, started_at: started_at&.to_i, finished_at: finished_at&.to_i }
  end
end
