# WhatsApp Flows of a WhatsApp Cloud API inbox, as listed by the Meta Flows API, plus
# what the administrator configured for each one (copy answers to the contact).
# Lead rules can now fire when a contact answers a given Flow.
class CreateWhatsappFlows < ActiveRecord::Migration[7.1]
  def change
    create_table :whatsapp_flows do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :flow_id, null: false
      t.string :name, null: false
      t.string :status, null: false, default: 'DRAFT'
      t.jsonb :categories, null: false, default: []
      t.string :json_version
      t.jsonb :validation_errors, null: false, default: []
      t.jsonb :screens, null: false, default: []
      t.jsonb :field_labels, null: false, default: {}
      t.jsonb :field_options, null: false, default: {}
      t.jsonb :contact_mapping, null: false, default: {}
      t.datetime :synced_at
      t.timestamps
    end

    add_index :whatsapp_flows, [:inbox_id, :flow_id], unique: true
    add_reference :crm_lead_rules, :whatsapp_flow, null: true, foreign_key: { on_delete: :nullify }
  end
end
