# Auditoria da IA of one account (Agente de IA > Auditoria da IA): whether the
# daily audit runs, which inboxes, who it rates (people, the AI or both), the conversations
# in which statuses (resolved and snoozed by default; calls are rated whatever the status),
# the local time of the day it runs and whether each attendant sees their own
# summary. How many conversations it may read is the one limit of the Curador e
# Auditor (Crm::Ai::DailyLimit); the daily_limit column is no longer used. Off by
# default. Administrators only.
#
#   CrmAiAuditSetting.for(account)   # saved row or a new one with the defaults
#   CrmAiAuditSetting.for!(account)  # saves it with the example criteria the first time
class CrmAiAuditSetting < ApplicationRecord
  logs_activity ignore: %i[last_run_on]

  AUDIENCES = %w[both humans ai].freeze
  RUN_AT_FORMAT = /\A([01]\d|2[0-3]):[0-5]\d\z/
  # Before noon the audit rates the day before (a run at 00:30 rates the whole previous day).
  NOON = '12:00'.freeze

  belongs_to :account

  validates :account_id, uniqueness: true
  validates :audience, inclusion: { in: AUDIENCES }
  validates :run_at, format: { with: RUN_AT_FORMAT }
  validate :inboxes_of_account
  validate :known_statuses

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

  # At least one.
  def known_statuses
    self.conversation_statuses = Array(conversation_statuses).map(&:to_s).compact_blank.uniq
    return if conversation_statuses.any? && (conversation_statuses - Conversation.statuses.keys).empty?

    errors.add(:conversation_statuses, :invalid)
  end

  def inboxes_of_account
    ids = Array(inbox_ids).map(&:to_i).uniq
    self.inbox_ids = ids
    return if ids.empty? || Inbox.where(account_id: account_id, id: ids).count == ids.size

    errors.add(:inbox_ids, :invalid)
  end
end
