# The AI keeps its own notes of each contact (Crm::Ai::ContactMemoryReading), next to the ones of the team:
# - crm_contact_memories.kind: what a note of the AI is about (nil in the notes of the team);
# - crm_contact_memory_reads: the last message read in each conversation, so none is read (and paid for) twice;
# - crm_ai_settings.contact_memory_enabled: the switch of the account, on.
class AddAiNotesToCrmContactMemories < ActiveRecord::Migration[7.1]
  def change
    add_column :crm_contact_memories, :kind, :string, limit: 20
    add_column :crm_ai_settings, :contact_memory_enabled, :boolean, null: false, default: true

    create_table :crm_contact_memory_reads do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.bigint :last_message_id, null: false
      t.timestamps
    end
  end
end
