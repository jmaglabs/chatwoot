# WhatsApp groups (WAHA) become conversations of their own: they live in the "Grupos" list and stay out of
# the other conversation lists, counts and automatic answers. Adding a column with a constant default does
# not rewrite the table; the small partial index is built concurrently.
class AddGroupChatToConversations < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  def up
    add_column :conversations, :group_chat, :boolean, default: false, null: false, if_not_exists: true
    add_index :conversations, [:account_id, :inbox_id], where: 'group_chat', name: 'index_conversations_on_group_chat',
                                                        algorithm: :concurrently, if_not_exists: true
  end

  def down
    remove_index :conversations, name: 'index_conversations_on_group_chat', algorithm: :concurrently, if_exists: true
    remove_column :conversations, :group_chat, if_exists: true
  end
end
