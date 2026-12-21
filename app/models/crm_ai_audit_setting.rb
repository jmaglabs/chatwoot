# Auditoria da IA of one account (Agente de IA > Auditoria da IA): whether the
# daily audit runs, which inboxes and who it rates (people, the AI or both),
# the local time of the day it runs, how many conversations and calls the AI
# may read a day, and whether each attendant sees their own summary. Off by
# default. Administrators only.
#
#   CrmAiAuditSetting.for(account)   # saved row or a new one with the defaults
#   CrmAiAuditSetting.for!(account)  # saves it with the example criteria the first time
# == Schema Information
#
# Table name: crm_ai_audit_settings
#
#  id                :bigint           not null, primary key
#  audience          :string(10)       default("both"), not null
#  daily_limit       :integer          default(30), not null
#  enabled           :boolean          default(FALSE), not null
#  inbox_ids         :bigint           default([]), not null, is an Array
#  include_calls     :boolean          default(TRUE), not null
#  last_run_on       :date
#  run_at            :string(5)        default("23:00"), not null
#  share_with_agents :boolean          default(FALSE), not null
#  created_at        :datetime         not null
#  updated_at        :datetime         not null
#  account_id        :bigint           not null
#
# Indexes
#
#  index_crm_ai_audit_settings_on_account_id  (account_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#
class CrmAiAuditSetting < ApplicationRecord
  AUDIENCES = %w[both humans ai].freeze
  RUN_AT_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/
  MAX_DAILY_LIMIT = 200
  # Before noon the audit rates the day before (a run at 00:30 rates the whole previous day).
  NOON = '12:00'.freeze

  belongs_to :account

  validates :account_id, uniqueness: true
  validates :audience, inclusion: { in: AUDIENCES }
  validates :run_at, format: { with: RUN_AT_FORMAT }
  validates :daily_limit, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_DAILY_LIMIT }
  validate :inboxes_of_account

  def self.for(account)
    find_or_initialize_by(account_id: account.id)
  end

  def self.for!(account)
    setting = self.for(account)
    return setting if setting.persisted?

    transaction do
      setting.save!
      CrmAiAuditCriterion.seed_examples!(account)
    end
    setting
  rescue ActiveRecord::RecordNotUnique
    find_by!(account_id: account.id)
  end

  def rates_humans?
    audience != 'ai'
  end

  def rates_ai?
    audience != 'humans'
  end

  # The day a run that starts at `time` (account time zone) rates.
  def report_date_at(time)
    run_at < NOON ? time.to_date - 1 : time.to_date
  end

  # Whether the run of `time`'s report day is due and not done yet.
  def due_at?(time)
    time.strftime('%H:%M') >= run_at && (last_run_on.nil? || last_run_on < report_date_at(time))
  end

  private

  def inboxes_of_account
    ids = Array(inbox_ids).map(&:to_i).uniq
    self.inbox_ids = ids
    return if ids.empty? || Inbox.where(account_id: account_id, id: ids).count == ids.size

    errors.add(:inbox_ids, :invalid)
  end
end
