# A follow-up paused by a person keeps its step and the time it still had to wait.
class AddPausedAtToCrmFollowupRuns < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_followup_runs, :paused_at, :datetime
  end
end
