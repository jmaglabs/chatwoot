# The way back of a case: what the team answered, whether it reached the
# customer (and why not), and what the customer answered. Only adds: existing
# cases stay as they are, with an empty history.
class CreateSupportCaseEvents < ActiveRecord::Migration[7.1]
  def change
    add_reference :support_cases, :crm_ai_agent, foreign_key: { on_delete: :nullify }
    add_column :support_cases, :outcome, :string, limit: 20
    add_column :support_cases, :waiting_on, :string, limit: 20
    add_column :support_cases, :attention, :string, limit: 20

    create_table :support_case_events do |t|
      t.references :support_case, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :user, foreign_key: { on_delete: :nullify }
      t.references :message, type: :integer, foreign_key: { on_delete: :nullify }
      t.string :kind, null: false, limit: 30
      t.text :content
      t.text :customer_text
      t.string :request_token, limit: 64
      t.string :delivery_status, limit: 20
      t.string :delivery_reason, limit: 60
      t.datetime :delivered_at
      t.timestamps

      t.index [:support_case_id, :id]
      t.index [:support_case_id, :request_token], unique: true, where: 'request_token IS NOT NULL'
    end
  end
end
