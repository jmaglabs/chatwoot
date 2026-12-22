# Situation and temperature of a lead, with who changed them, plus the history
# of the changes. Marks that already exist start as "new" and without temperature.
class AddPipelineToCrmLeadMarks < ActiveRecord::Migration[8.0]
  def change
    add_pipeline_columns
    create_lead_changes
    reversible { |direction| direction.up { backfill_status_dates } }
  end

  private

  # status_task: the card that set the current status by itself. Empty when a
  # person did it. previous_status is what the lead goes back to without that card.
  def add_pipeline_columns
    change_table :crm_lead_marks, bulk: true do |t|
      t.string :status, null: false, limit: 20, default: 'new'
      t.datetime :status_changed_at
      t.references :status_changed_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.references :status_task, foreign_key: { to_table: :crm_tasks, on_delete: :nullify }
      t.string :previous_status, limit: 20
      t.string :lost_reason, limit: 20
      t.string :lost_reason_text, limit: 255
      t.string :temperature, limit: 10

      t.index [:account_id, :status, :status_changed_at], name: 'index_crm_lead_marks_on_account_status_and_date'
    end
  end

  def create_lead_changes
    create_table :crm_lead_changes do |t| # rubocop:disable Rails/CreateTableWithTimestamps -- changed_at
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.references :task, foreign_key: { to_table: :crm_tasks, on_delete: :nullify }
      t.string :field, null: false, limit: 20
      t.string :from_value, limit: 20
      t.string :to_value, limit: 20
      t.string :reason, limit: 20
      t.string :reason_text, limit: 255
      t.datetime :changed_at, null: false

      t.index [:account_id, :changed_at]
    end
  end

  def backfill_status_dates
    marks = Class.new(ActiveRecord::Base) { self.table_name = 'crm_lead_marks' }
    marks.reset_column_information
    marks.update_all(status_changed_at: marks.arel_table[:marked_at]) # rubocop:disable Rails/SkipsModelValidations
  end
end
