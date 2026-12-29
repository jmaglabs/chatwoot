class AddConversationStatusesToCrmAiAudit < ActiveRecord::Migration[7.1]
  # The audit rates finished conversations. One that was answered and is not finished yet waits here.
  def change
    add_column :crm_ai_audit_settings, :conversation_statuses, :string, array: true, null: false, default: %w[resolved snoozed]
    # The first day the rating read, when the service took more than one (nil: only its report_date).
    add_column :crm_ai_audit_reviews, :since, :date

    create_table :crm_ai_audit_waits do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :conversation, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.date :since, null: false
      t.timestamps
    end
  end
end
