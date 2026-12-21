# == Schema Information
#
# Table name: crm_followup_run_events
#
#  id         :bigint           not null, primary key
#  detail     :jsonb            not null
#  kind       :string(40)       not null
#  created_at :datetime         not null
#  account_id :bigint           not null
#  run_id     :bigint           not null
#  step_id    :string(40)
#
# Indexes
#
#  index_crm_followup_run_events_on_run_id_and_created_at  (run_id,created_at)
#
# Foreign Keys
#
#  fk_rails_...  (account_id => accounts.id) ON DELETE => cascade
#  fk_rails_...  (run_id => crm_followup_runs.id) ON DELETE => cascade
#
# Timeline of a follow-up run: one row per step taken (and per start/end).
class CrmFollowupRunEvent < ApplicationRecord
  belongs_to :account
  belongs_to :run, class_name: 'CrmFollowupRun', inverse_of: :events

  validates :kind, presence: true, length: { maximum: 40 }
end
