class CreateSupportCases < ActiveRecord::Migration[8.0]
  def change
    create_table :support_cases do |t|
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :opened_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :resolved_by, foreign_key: { to_table: :users, on_delete: :nullify }
      t.references :source_message, type: :integer, foreign_key: { to_table: :messages, on_delete: :nullify }
      t.string :title, null: false, limit: 160
      t.text :details, null: false
      t.text :resolution
      t.datetime :resolved_at
      t.timestamps

      t.index [:conversation_id, :resolved_at, :created_at]
    end
  end
end
