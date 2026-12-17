class CreateCrmCampaigns < ActiveRecord::Migration[8.0]
  # Funnel campaigns: an administrator picks CRM cards (audience) and sends them
  # one message or enrolls them in a follow-up flow. Born as a draft; only an
  # explicit "Start" sends anything. Gone with the account; the flow and the
  # people stay optional.
  def change
    create_table :crm_campaigns do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, limit: 120, null: false
      t.string :kind, limit: 20, null: false
      t.text :content
      t.references :followup_flow, foreign_key: { to_table: :crm_followup_flows, on_delete: :nullify }
      t.jsonb :audience, null: false, default: {}
      t.string :status, limit: 20, null: false, default: 'draft'
      t.integer :recipients_count, null: false, default: 0
      t.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.references :started_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.datetime :started_at
      t.datetime :finished_at
      t.timestamps

      t.index 'account_id, lower((name)::text)', unique: true, name: 'index_crm_campaigns_on_account_and_lower_name'
      t.index [:account_id, :status, :created_at], name: 'index_crm_campaigns_on_account_status_created'
    end
  end
end
