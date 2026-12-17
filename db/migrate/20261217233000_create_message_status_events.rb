class CreateMessageStatusEvents < ActiveRecord::Migration[8.0]
  def change
    # When each step of a message happened (sent to the platform, delivered,
    # read by the customer, failed, edited, deleted). Fed by Message callbacks;
    # messages created before this table have no rows and show "not recorded".
    create_table :message_status_events do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :message, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :event, null: false
      t.datetime :occurred_at, null: false
      t.text :external_error
      t.datetime :created_at, null: false
    end

    add_index :message_status_events, [:message_id, :occurred_at]
    add_index :message_status_events, [:account_id, :occurred_at]
  end
end
