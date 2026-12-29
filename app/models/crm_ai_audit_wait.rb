# == Schema Information
#
# Table name: crm_ai_audit_waits
#
#  id              :bigint           not null, primary key
#  since           :date             not null
#  created_at      :datetime         not null
#  updated_at      :datetime         not null
#  account_id      :bigint           not null
#  conversation_id :bigint           not null
#
# Indexes
#
#  index_crm_ai_audit_waits_on_account_id       (account_id)
#  index_crm_ai_audit_waits_on_conversation_id  (conversation_id) UNIQUE
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (conversation_id => conversations.id) ON DELETE => cascade
#
# A conversation answered on a day of the daily audit (Crm::Ai::DailyAudit) that was not in one of the
# statuses it rates yet, such as one still open. The audit of the day it gets there rates it from `since`
# on, the first day not rated yet. Only conversations the audit saw go in, so old ones are never rated by themselves.
class CrmAiAuditWait < ApplicationRecord
  belongs_to :account
  belongs_to :conversation

  validates :since, presence: true

  # One row per conversation, with the earliest day.
  def self.start!(account, conversation_ids, date)
    now = Time.current
    conversation_ids.each_slice(1_000) do |ids|
      rows = ids.map { |id| { account_id: account.id, conversation_id: id, since: date, created_at: now, updated_at: now } }
      # rubocop:disable Rails/SkipsModelValidations
      upsert_all(rows, unique_by: :conversation_id,
                       on_duplicate: Arel.sql('since = LEAST(crm_ai_audit_waits.since, excluded.since), updated_at = excluded.updated_at'))
      # rubocop:enable Rails/SkipsModelValidations
    end
  end

  # Rated up to `date`: it waits no more, unless it was answered again after that day.
  def self.finish!(conversation, date, answered_later:)
    wait = where(conversation_id: conversation.id).where(since: ..date)
    answered_later ? wait.find_each { |row| row.update!(since: date + 1) } : wait.delete_all
  end
end
