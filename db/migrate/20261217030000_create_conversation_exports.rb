# Exportar conversa (PDF): histórico das exportações de cada conversa, com quem
# pediu, as opções, o resultado e os hashes SHA-256 do conteúdo e do arquivo.
# O arquivo vale 30 dias (expires_at); depois some, e o registro fica.
class CreateConversationExports < ActiveRecord::Migration[7.1]
  def change
    create_table :conversation_exports do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :conversation, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.references :user, index: false, foreign_key: { on_delete: :nullify }
      t.integer :status, null: false, default: 0
      t.jsonb :options, null: false, default: {}
      t.integer :messages_count
      t.string :content_sha256, limit: 64
      t.string :file_sha256, limit: 64
      t.bigint :file_size
      t.string :error_message
      t.datetime :started_at
      t.datetime :completed_at
      t.datetime :expires_at
      t.timestamps
    end

    add_index :conversation_exports, [:conversation_id, :created_at]
    add_index :conversation_exports, [:account_id, :created_at]
    add_index :conversation_exports, :expires_at, where: 'status = 2'
  end
end
