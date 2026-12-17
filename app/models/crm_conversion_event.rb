# == Schema Information
#
# Table name: crm_conversion_events
#
#  id              :bigint           not null, primary key
#  attempts        :integer          default(0), not null
#  currency        :string(3)
#  ctwa_clid       :string(255)
#  error_code      :integer
#  error_message   :string(255)
#  error_subcode   :integer
#  event_time      :datetime         not null
#  fbtrace_id      :string(64)
#  http_status     :integer
#  match_type      :string(20)       default("ctwa_clid"), not null
#  meta_event      :string(40)       not null
#  retryable       :boolean          default(FALSE), not null
#  sent_at         :datetime
#  skip_reason     :string(40)
#  status          :string(20)       default("pending"), not null
#  test            :boolean          default(FALSE), not null
#  value           :decimal(12, 2)
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  ad_click_id     :bigint
#  ad_id           :bigint
#  contact_id      :bigint
#  conversation_id :bigint
#  event_id        :string(120)      not null
#  inbox_id        :bigint
#  rule_id         :bigint
#  task_id         :bigint
#
# Indexes
#
#  index_crm_conversion_events_on_account_id_and_created_at  (account_id,created_at)
#  index_crm_conversion_events_on_account_id_and_event_id    (account_id,event_id) UNIQUE
#  index_crm_conversion_events_on_contact_id                 (contact_id)
#  index_crm_conversion_events_on_status_and_updated_at      (status,updated_at)
#  index_crm_conversion_events_on_task_id                    (task_id)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (ad_click_id => crm_ad_clicks.id) ON DELETE => nullify
#  fk_rails_...  (ad_id => crm_ads.id) ON DELETE => nullify
#  fk_rails_...  (contact_id => contacts.id) ON DELETE => nullify
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => nullify
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => nullify
#  fk_rails_...  (task_id => crm_tasks.id) ON DELETE => nullify
#

# One conversion event of an account for the Meta Conversions API: the outbox
# row, the line of the "Send history" and, later, the source of the ads report.
# Only ids, the Meta click id and the sale value are kept: never a phone, an
# e-mail or a name.
#
# Status: pending (waiting to go) -> sending -> sent, or failed (retryable or
# not), skipped (with skip_reason, never sent) or expired (too old for Meta).
class CrmConversionEvent < ApplicationRecord
  STATUSES = %w[pending sending sent failed skipped expired].freeze
  SKIP_REASONS = %w[module_off disabled no_token consent no_dataset waha_unsupported inbox_unsupported no_click no_value
                    invalid_event].freeze
  MATCH_TYPES = %w[ctwa_clid hashed none].freeze
  # Meta refuses events older than 7 days (and the whole batch with them): keep a margin.
  SEND_LIMIT = (6.days + 20.hours)
  # Failed events are sent again (automatically or by the "Try again" button) only while younger than this.
  RETRY_LIMIT = 6.days
  # A pending or sending row untouched for this long lost its job: the hourly retry puts it back in the queue.
  STUCK_AFTER = 30.minutes
  OPEN_STATUSES = %w[pending sending].freeze
  # Skips the account can fix on the Meta page (or, for the value, on the card): "Try again" is offered.
  FIXABLE_SKIPS = %w[module_off disabled no_token consent no_dataset no_value].freeze

  belongs_to :account
  belongs_to :inbox, optional: true
  belongs_to :contact, optional: true
  belongs_to :conversation, optional: true
  belongs_to :ad, class_name: 'CrmAd', optional: true

  validates :meta_event, presence: true, length: { maximum: 40 }
  validates :event_id, presence: true, length: { maximum: 120 }
  validates :event_time, presence: true
  validates :status, inclusion: { in: STATUSES }
  validates :skip_reason, inclusion: { in: SKIP_REASONS }, allow_nil: true
  validates :match_type, inclusion: { in: MATCH_TYPES }

  scope :recent_first, -> { order(created_at: :desc, id: :desc) }
  scope :stuck, -> { where(status: OPEN_STATUSES).where(updated_at: ...STUCK_AFTER.ago) }
  scope :auto_retry, -> { where(status: 'failed', retryable: true) }
  scope :sendable_age, -> { where(event_time: SEND_LIMIT.ago..) }
  scope :too_old, -> { where(event_time: ...SEND_LIMIT.ago) }

  class << self
    # Saves a new event unless the account already has one with the same
    # event_id (INSERT ... ON CONFLICT DO NOTHING, safe under concurrency), and
    # queues the sending of a pending one. Returns the new row, or nil for a
    # duplicate.
    def record(attributes)
      attributes = attributes.to_h.symbolize_keys
      now = Time.current
      row = { status: 'pending', match_type: 'ctwa_clid', test: false, retryable: false, attempts: 0, created_at: now, updated_at: now }
            .merge(attributes)
      inserted = insert_all([row], unique_by: %i[account_id event_id], returning: %w[id]) # rubocop:disable Rails/SkipsModelValidations
      return if inserted.rows.empty?

      event = find(inserted.rows.first.first)
      MetaCapi::SendJob.perform_later(event.id) if event.status == 'pending'
      event
    end

    # Numbers for the status line of the Meta page.
    def summary_for(account_id)
      scope = where(account_id: account_id)
      day = scope.where(created_at: 24.hours.ago..)
      {
        last_sent_at: scope.where(status: 'sent').maximum(:sent_at),
        sent_24h: day.where(status: 'sent').count,
        failed_24h: day.where(status: %w[failed expired]).count,
        waiting: scope.where(status: OPEN_STATUSES).count
      }
    end
  end

  # The "Try again" button: failed events, or events skipped for a reason the
  # account can fix, still young enough for Meta.
  def manual_retry_allowed?
    return false if event_time.blank? || event_time <= RETRY_LIMIT.ago

    status == 'failed' || (status == 'skipped' && FIXABLE_SKIPS.include?(skip_reason))
  end

  # Puts the event back in the queue (the "Try again" button).
  def retry!
    update!(status: 'pending', retryable: false)
    MetaCapi::SendJob.perform_later(id)
  end

  def too_old?
    event_time.blank? || event_time <= SEND_LIMIT.ago
  end
end
