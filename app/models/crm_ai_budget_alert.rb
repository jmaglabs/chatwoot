# == Schema Information
#
# Table name: crm_ai_budget_alerts
#
#  id                 :bigint           not null, primary key
#  acknowledged_at    :datetime
#  budget_cents       :integer          not null
#  month              :date             not null
#  percent            :integer          not null
#  spent_cents        :decimal(14, 6)   not null
#  created_at         :datetime         not null
#  updated_at         :datetime         not null
#  account_id         :bigint           not null
#  acknowledged_by_id :bigint
#
# Indexes
#
#  index_crm_ai_budget_alerts_once  (account_id,month,budget_cents,percent) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (acknowledged_by_id => users.id) ON DELETE => nullify
#
# It stays open until an administrator says it was seen, the limit changes or the month ends.
class CrmAiBudgetAlert < ApplicationRecord
  CABLE_EVENT = 'crm.ai_budget_alert.updated'.freeze
  LIMIT_REACHED = 100
  STATUSES = %w[open released].freeze

  belongs_to :account
  belongs_to :acknowledged_by, class_name: 'User', optional: true

  scope :alerts, ->(month) { where(acknowledged_at: nil, month: month) }
  scope :closed, ->(month) { where.not(acknowledged_at: nil).or(where(month: ...month)) }
  scope :recent_first, -> { order(created_at: :desc, id: :desc) }

  after_commit :broadcast_alert, on: [:create, :update]

  # True only for the call that created the alert, also with calls at the same time.
  def self.raise_once(account, spent_cents:, **level)
    return false if exists?(account_id: account.id, **level)

    create_or_find_by!(account: account, **level) { |alert| alert.spent_cents = spent_cents }.previously_new_record?
  end

  # The first administrator who saw it stays on record.
  def acknowledge!(user = nil)
    update!(acknowledged_at: Time.current, acknowledged_by: user) if acknowledged_at.nil?
  end

  def open?
    acknowledged_at.nil? && month >= Crm::Ai::Budget.current_month(account)
  end

  def status
    open? ? 'open' : 'released'
  end

  private

  def broadcast_alert
    tokens = account.administrators.pluck(:pubsub_token).compact
    return if tokens.empty?

    ActionCableBroadcastJob.perform_later(tokens, CABLE_EVENT, { account_id: account_id, created: previously_new_record?,
                                                                 budget_alert: { id: id, status: status, percent: percent } })
  end
end
