class CreateCrmCampaignRecipients < ActiveRecord::Migration[8.0]
  # One card (conversation) reached by a funnel campaign and what happened to
  # it. One row per conversation and campaign. Gone with the campaign, the
  # conversation or the contact; the card and the follow-up run stay optional.
  def change
    create_table :crm_campaign_recipients do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :campaign, null: false, foreign_key: { to_table: :crm_campaigns, on_delete: :cascade }, index: false
      t.references :crm_task, foreign_key: { on_delete: :nullify }
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }
      t.references :contact, foreign_key: { on_delete: :cascade }
      t.string :status, limit: 20, null: false, default: 'pending'
      t.string :error_code, limit: 60
      t.references :crm_followup_run, foreign_key: { on_delete: :nullify }
      t.timestamps

      t.index [:campaign_id, :conversation_id], unique: true, name: 'index_crm_campaign_recipients_on_campaign_and_conversation'
      t.index [:campaign_id, :status], name: 'index_crm_campaign_recipients_on_campaign_and_status'
    end
  end
end
