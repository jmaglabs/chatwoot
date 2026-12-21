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
# Timeline of a follow-up run: one row per step taken (and per start/end).
class CrmFollowupRunEvent < ApplicationRecord
  belongs_to :account
  belongs_to :run, class_name: 'CrmFollowupRun', inverse_of: :events

  validates :kind, presence: true, length: { maximum: 40 }
end
