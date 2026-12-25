# The Curador de conhecimento (Equipe de IA) now owns "Aprender com as conversas".
# Its switch stays self_learning_enabled, so every account keeps what it had on;
# the new columns hold what used to be fixed in the code:
# - self_learning_schedule: 'daily' (once a day, as before) or 'on_demand' (only when
#   an administrator asks, in the Central de IA or on the card of the agent);
# - self_learning_daily_limit: conversations read by the daily run (was 10);
# - self_learning_confirm_cents: above this estimate (US dollar cents), a request asks
#   for a confirmation before it reads.
# crm_ai_learning_reads: the conversations already read, so a conversation that did
# not change since is not read (and paid for) again.
class AddCuratorToCrmAiSettings < ActiveRecord::Migration[7.1]
  def change
    change_table :crm_ai_settings, bulk: true do |t|
      t.string :self_learning_schedule, limit: 20, null: false, default: 'daily'
      t.integer :self_learning_daily_limit, null: false, default: 10
      t.integer :self_learning_confirm_cents, null: false, default: 100
    end

    create_table :crm_ai_learning_reads do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.datetime :read_at, null: false
      t.bigint :last_message_id
      t.timestamps
    end
    add_index :crm_ai_learning_reads, [:account_id, :read_at], name: 'index_crm_ai_learning_reads_on_account_read_at'
  end
end
