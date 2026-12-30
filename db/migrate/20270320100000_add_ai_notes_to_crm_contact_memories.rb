# The AI keeps its own notes of each contact (Crm::Ai::ContactMemoryReading), next to the ones of the team:
# - crm_contact_memories.kind: what a note of the AI is about (nil in the notes of the team);
# - crm_contact_memory_reads: the last message read in each conversation, so none is read (and paid for) twice;
# - crm_ai_settings.contact_memory_enabled: the switch of the account, on;
# - contacts.typed_link_at: since when the contact has an email or phone nobody proved (Crm::Ai::PersonProof).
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

    add_column :contacts, :typed_link_at, :datetime
    reversible { |direction| direction.up { mark_leads_from_forms } }
  end

  private

  # The contacts a form already gave an email and a phone to, as far as it is still known. With forms on different days,
  # which one brought each detail is not known: the contact is taken as joined (Crm::Ai::PersonProof::ALWAYS).
  def mark_leads_from_forms
    execute(<<~SQL.squish)
      UPDATE contacts SET typed_link_at = typed.since
      FROM (
        SELECT contact_id, CASE WHEN MAX(since) - MIN(since) > INTERVAL '1 minute' THEN TIMESTAMP 'epoch' ELSE MIN(since) END AS since FROM (
          SELECT contact_id, created_at AS since FROM crm_lead_source_events WHERE contact_id IS NOT NULL AND status = 0
          UNION ALL
          SELECT contact_id, marked_at AS since FROM crm_lead_marks WHERE origin = 'lead_source'
        ) AS known GROUP BY contact_id
      ) AS typed
      WHERE contacts.id = typed.contact_id AND contacts.email <> '' AND contacts.phone_number <> ''
    SQL
  end
end
