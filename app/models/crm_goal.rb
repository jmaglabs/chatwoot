# == Schema Information
#
# Table name: crm_goals
#
#  id            :bigint           not null, primary key
#  metric        :string(20)       not null
#  period_start  :date             not null
#  target        :bigint           not null
#  created_at    :datetime         not null
#  updated_at    :datetime         not null
#  account_id    :bigint           not null
#  created_by_id :bigint
#  funnel_id     :bigint
#  user_id       :bigint
#
# Indexes
#
#  index_crm_goals_on_funnel_id  (funnel_id)
#  index_crm_goals_on_user_id    (user_id)
#  index_crm_goals_uniqueness    (account_id, period_start, metric, COALESCE(funnel_id, (0)::bigint), COALESCE(user_id, (0)::bigint)) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (created_by_id => users.id) ON DELETE => nullify
#  fk_rails_...  (funnel_id => crm_funnels.id) ON DELETE => cascade
#  fk_rails_...  (user_id => users.id) ON DELETE => cascade
#
# Monthly sales goal (CRM > Metas). `user_id` null is the team goal and
# `funnel_id` null covers every funnel. `metric` is `won_count` (cards won) or
# `won_value` (sum of the won cards' Valor, so `target` is in cents). Only
# administrators change goals; every change goes to the audit log.
class CrmGoal < ApplicationRecord
  METRICS = %w[won_count won_value].freeze
  MAX_TARGET = { 'won_count' => 1_000_000, 'won_value' => CrmTask::MAX_VALUE_CENTS }.freeze
  MONTH_FORMAT = /\A(\d{4})-(\d{2})\z/
  DEFAULT_TIMEZONE = 'America/Sao_Paulo'.freeze

  belongs_to :account
  belongs_to :funnel, class_name: 'CrmFunnel', optional: true
  belongs_to :user, optional: true
  belongs_to :created_by, class_name: 'User', optional: true

  audited associated_with: :account, only: %i[funnel_id user_id metric period_start target]

  validates :metric, inclusion: { in: METRICS, message: ->(*) { error_text(:metric_invalid) } }
  validates :period_start, presence: { message: ->(*) { error_text(:month_invalid) } }
  validates :target, numericality: { only_integer: true, greater_than: 0, message: ->(*) { error_text(:target_invalid) } }
  validates :period_start, uniqueness: { scope: %i[account_id funnel_id user_id metric], message: ->(*) { error_text(:goal_taken) } }
  validate :target_within_limit
  validate :period_starts_a_month
  validate :records_belong_to_account

  before_validation :normalize_period_start

  scope :for_month, ->(date) { where(period_start: date.beginning_of_month) }

  def self.error_text(key)
    I18n.t("crm_goals.errors.#{key}")
  end

  # Account timezone (Configurações > Conta), so a month starts at local midnight.
  def self.timezone_for(account)
    name = account.reporting_timezone.presence
    name && ActiveSupport::TimeZone[name] ? name : DEFAULT_TIMEZONE
  end

  # "2026-12" -> Date 2026-12-01; nil for anything else.
  def self.parse_month(value)
    match = MONTH_FORMAT.match(value.to_s)
    return if match.nil?

    Date.new(match[1].to_i, match[2].to_i, 1)
  rescue Date::Error
    nil
  end

  def month
    period_start&.strftime('%Y-%m')
  end

  def as_json_data
    {
      id: id, metric: metric, month: month, target: target, funnel_id: funnel_id, user_id: user_id,
      funnel: funnel && { id: funnel.id, name: funnel.name },
      user: user && { id: user.id, name: user.name, available_name: user.available_name, thumbnail: user.avatar_url },
      created_at: created_at&.iso8601, updated_at: updated_at&.iso8601
    }
  end

  private

  def normalize_period_start
    self.period_start = period_start&.beginning_of_month
  end

  def target_within_limit
    limit = MAX_TARGET[metric]
    return if limit.nil? || target.nil? || target <= limit

    errors.add(:target, self.class.error_text(:target_invalid))
  end

  def period_starts_a_month
    return if period_start.nil? || period_start.day == 1

    errors.add(:period_start, self.class.error_text(:month_invalid))
  end

  def records_belong_to_account
    errors.add(:funnel, self.class.error_text(:funnel_not_found)) if funnel && funnel.account_id != account_id
    return if user_id.nil? || account&.account_users&.exists?(user_id: user_id)

    errors.add(:user, self.class.error_text(:user_not_in_account))
  end
end
