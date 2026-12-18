# The WhatsApp customer service window, with its own record (before, it was the created_at of the last message).
#
# New tables only: no row is written here and no old conversation is recalculated. A contact without a row keeps
# the previous calculation until the next event of this contact (see Whatsapp::ServiceWindow::State).
class CreateWhatsappServiceWindows < ActiveRecord::Migration[7.1]
  def change
    create_windows
    create_events
  end

  private

  # One row per customer and number: Meta counts the window by this pair, not by conversation.
  def create_windows
    create_table :whatsapp_service_windows do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.references :contact_inbox, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.datetime :last_customer_window_activity_at
      t.string :last_activity_type, limit: 40
      t.datetime :last_ad_interaction_at
      t.datetime :free_entry_point_started_at
      t.datetime :free_entry_point_expires_at
      t.boolean :free_entry_point_expiry_from_meta, null: false, default: false
      t.string :free_entry_point_meta_id, limit: 120
      t.timestamps
    end
  end

  # What opened the window and every call, ad and Free Entry Point, with the rule that decided.
  def create_events
    create_table :whatsapp_service_window_events do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :contact_inbox, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, foreign_key: { on_delete: :nullify }
      t.string :event_key, null: false
      t.string :event_type, null: false, limit: 40
      t.string :direction, limit: 10
      t.string :status, limit: 20
      t.datetime :occurred_at, null: false
      t.string :effect, null: false, limit: 10
      t.string :reason, null: false, limit: 40
      t.jsonb :details, null: false, default: {}
      t.timestamps
      t.index [:inbox_id, :event_key], unique: true
      t.index [:contact_inbox_id, :occurred_at]
      t.index [:event_type, :occurred_at]
      t.index :occurred_at
    end
  end
end
