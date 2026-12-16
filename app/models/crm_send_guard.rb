# == Schema Information
#
# Table name: crm_send_guards
#
#  id                       :bigint           not null, primary key
#  daily_cap                :integer
#  enabled                  :boolean          default(FALSE), not null
#  hourly_cap               :integer
#  max_bubble_chars         :integer
#  min_interval_seconds     :integer          default(0), not null
#  random_delay_max_seconds :integer          default(0), not null
#  random_delay_min_seconds :integer          default(0), not null
#  timezone                 :string
#  window_days              :integer          default([0, 1, 2, 3, 4, 5, 6]), not null, is an Array
#  window_end               :string(5)
#  window_start             :string(5)
#  created_at               :datetime         not null
#  updated_at               :datetime         not null
#  account_id               :bigint           not null
#  inbox_id                 :bigint           not null
#
# Indexes
#
#  index_crm_send_guards_on_account_id  (account_id)
#  index_crm_send_guards_on_inbox_id    (inbox_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (inbox_id => inboxes.id) ON DELETE => cascade
#

# Safety brakes of one inbox for automated outbound messages (follow-ups, AI
# agents, campaigns, lead sources). Human agent messages never pass here.
# Everything is off by default; an administrator turns it on per inbox.
class CrmSendGuard < ApplicationRecord
  DEFAULT_TIMEZONE = 'America/Sao_Paulo'.freeze
  ALL_DAYS = (0..6).to_a.freeze
  TIME_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/
  MAX_RANDOM_DELAY = 3600
  MAX_INTERVAL = 86_400
  MAX_CAP = 100_000
  BUBBLE_RANGE = (80..4000)

  belongs_to :account
  belongs_to :inbox

  before_validation :apply_defaults
  before_validation :normalize_values

  validates :inbox_id, uniqueness: true
  validates :min_interval_seconds, numericality: { only_integer: true, in: 0..MAX_INTERVAL, message: ->(*) { error_text(:interval_invalid) } }
  validates :random_delay_min_seconds, :random_delay_max_seconds,
            numericality: { only_integer: true, in: 0..MAX_RANDOM_DELAY, message: ->(*) { error_text(:random_delay_invalid) } }
  validates :hourly_cap, :daily_cap,
            numericality: { only_integer: true, in: 1..MAX_CAP, message: ->(*) { error_text(:cap_invalid) } }, allow_nil: true
  validates :max_bubble_chars,
            numericality: { only_integer: true, in: BUBBLE_RANGE, message: ->(*) { error_text(:bubble_invalid) } }, allow_nil: true
  validate :random_delay_order
  validate :window_format
  validate :window_days_valid
  validate :timezone_valid
  validate :inbox_in_account

  def self.error_text(key)
    I18n.t("crm_send_guards.errors.#{key}")
  end

  # Time zone used for the sending window: the guard's own, else the account's
  # reporting time zone, else São Paulo.
  def effective_timezone
    [timezone, account&.reporting_timezone, DEFAULT_TIMEZONE].find { |name| name.present? && ActiveSupport::TimeZone[name] }
  end

  def time_zone
    ActiveSupport::TimeZone[effective_timezone]
  end

  def window?
    window_start.present? && window_end.present?
  end

  # Minutes since midnight of the window start/end. Without a window the whole day is allowed.
  def window_start_minutes
    window? ? to_minutes(window_start) : 0
  end

  def window_end_minutes
    window? ? to_minutes(window_end) : 1440
  end

  def overnight?
    window_start_minutes > window_end_minutes
  end

  def random_delay?
    random_delay_max_seconds.to_i.positive?
  end

  private

  def to_minutes(value)
    hours, minutes = value.split(':').map(&:to_i)
    (hours * 60) + minutes
  end

  def apply_defaults
    self.account_id ||= inbox&.account_id
  end

  def normalize_values
    self.window_start = window_start.presence&.strip
    self.window_end = window_end.presence&.strip
    self.timezone = timezone.presence&.strip
    self.window_days = Array(window_days).compact_blank.map { |day| Integer(day, exception: false) || day }.uniq
    self.window_days = window_days.sort if window_days.all?(Integer)
  end

  def random_delay_order
    return if random_delay_min_seconds.blank? || random_delay_max_seconds.blank?
    return if random_delay_min_seconds <= random_delay_max_seconds

    errors.add(:random_delay_max_seconds, self.class.error_text(:random_delay_order))
  end

  def window_format
    return if window_start.blank? && window_end.blank?
    return errors.add(:window_start, self.class.error_text(:window_incomplete)) unless window?

    [:window_start, :window_end].each do |field|
      errors.add(field, self.class.error_text(:window_time_invalid)) unless TIME_FORMAT.match?(self[field])
    end
    errors.add(:window_end, self.class.error_text(:window_same_time)) if window_start == window_end
  end

  def window_days_valid
    return errors.add(:window_days, self.class.error_text(:window_days_blank)) if window_days.blank?
    return if window_days.all? { |day| ALL_DAYS.include?(day) }

    errors.add(:window_days, self.class.error_text(:window_days_invalid))
  end

  def timezone_valid
    return if timezone.blank? || ActiveSupport::TimeZone[timezone].present?

    errors.add(:timezone, self.class.error_text(:timezone_invalid))
  end

  def inbox_in_account
    return if inbox.blank? || inbox.account_id == account_id

    errors.add(:inbox_id, self.class.error_text(:inbox_not_in_account))
  end
end
