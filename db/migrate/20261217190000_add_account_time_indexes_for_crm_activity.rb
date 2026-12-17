# The CRM activity feed lists the latest stage changes, unmarked leads and
# ended follow-ups of one account, newest first.
class AddAccountTimeIndexesForCrmActivity < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def change
    add_index :crm_task_stage_changes, [:account_id, :changed_at], algorithm: :concurrently, if_not_exists: true
    add_index :crm_lead_marks, [:account_id, :unmarked_at], algorithm: :concurrently, if_not_exists: true
    add_index :crm_followup_runs, [:account_id, :ended_at], algorithm: :concurrently, if_not_exists: true
  end
end
