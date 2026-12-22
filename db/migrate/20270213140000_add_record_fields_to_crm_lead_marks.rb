# Full record of a lead (CrmLeadRecord): what it is interested in, how much it
# may be worth, the next step with its date and when it should close. Only new
# empty columns; nothing is filled in.
class AddRecordFieldsToCrmLeadMarks < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_lead_marks, bulk: true do |t|
      t.string :interest, limit: 255
      t.bigint :estimated_value_cents
      t.string :next_step, limit: 255
      t.datetime :next_step_at
      t.date :expected_close_on

      t.index [:account_id, :next_step_at], name: 'index_crm_lead_marks_on_account_and_next_step'
    end
  end
end
