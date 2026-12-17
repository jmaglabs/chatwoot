class CreateConversationReads < ActiveRecord::Migration[8.0]
  def change
    # When each agent opened a conversation that had something new for them.
    # Answers "who read this message, and when" in the message details; the
    # conversation's agent_last_seen_at keeps only the latest agent.
    create_table :conversation_reads do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :conversation, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.datetime :read_at, null: false
      t.datetime :created_at, null: false
    end

    add_index :conversation_reads, [:conversation_id, :user_id, :read_at], name: 'index_conversation_reads_on_conversation_user_read'
    add_index :conversation_reads, [:account_id, :read_at]
  end
end
