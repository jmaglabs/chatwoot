class CreateConversationCoAssignees < ActiveRecord::Migration[7.1]
  def change
    create_table :conversation_co_assignees do |t|
      t.bigint :account_id, null: false
      t.bigint :conversation_id, null: false
      t.bigint :user_id, null: false
      t.bigint :created_by_id
      t.timestamps
    end
    add_index :conversation_co_assignees, [:conversation_id, :user_id], unique: true
    add_index :conversation_co_assignees, [:account_id, :user_id]
    add_index :conversation_co_assignees, :user_id
  end
end
