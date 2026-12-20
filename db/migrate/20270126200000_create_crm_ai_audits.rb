# Auditoria da IA: once a day the AI rates the conversations and calls of the
# day with the criteria the administrator wrote, and suggests improvement
# points for each attendant. Off by default.
#   crm_ai_audit_settings: one row per account (on/off, inboxes, who is rated,
#                          time of the day, daily limit, sharing with attendants).
#   crm_ai_audit_criteria: what the AI rates, with a weight and a 0-10 or yes/no scale.
#   crm_ai_audit_reviews:  one rating per day and conversation or call. The excerpt
#                          and texts have e-mails, documents and phones masked.
class CreateCrmAiAudits < ActiveRecord::Migration[7.1]
  def change
    create_settings
    create_criteria
    create_reviews
  end

  private

  def create_settings
    create_table :crm_ai_audit_settings do |t|
      t.references :account, null: false, index: { unique: true }, foreign_key: { on_delete: :cascade }
      t.boolean :enabled, null: false, default: false
      t.bigint :inbox_ids, array: true, null: false, default: []
      t.string :audience, limit: 10, null: false, default: 'both'
      t.string :run_at, limit: 5, null: false, default: '23:00'
      t.integer :daily_limit, null: false, default: 30
      t.boolean :include_calls, null: false, default: true
      t.boolean :share_with_agents, null: false, default: false
      t.date :last_run_on
      t.timestamps
    end
  end

  def create_criteria
    create_table :crm_ai_audit_criteria do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.string :name, limit: 80, null: false
      t.string :description, limit: 300
      t.integer :weight, null: false, default: 1
      t.string :scale, limit: 10, null: false, default: 'score'
      t.integer :position, null: false, default: 0
      t.boolean :active, null: false, default: true
      t.timestamps
    end
    add_index :crm_ai_audit_criteria, [:account_id, :position], name: 'index_crm_ai_audit_criteria_on_account_position'
  end

  def create_reviews
    create_table :crm_ai_audit_reviews do |t|
      t.references :account, null: false, index: false, foreign_key: { on_delete: :cascade }
      t.date :report_date, null: false
      t.string :subject_type, limit: 40, null: false
      t.bigint :subject_id, null: false
      t.bigint :conversation_id
      t.bigint :agent_id
      t.bigint :crm_ai_agent_id
      t.string :handled_by, limit: 10, null: false
      t.string :channel, limit: 15, null: false
      t.string :status, limit: 20, null: false
      t.decimal :score, precision: 4, scale: 1
      t.jsonb :scores, null: false, default: {}
      t.jsonb :call_data, null: false, default: {}
      %i[summary improvement].each { |column| t.string column, limit: 500 }
      t.string :excerpt, limit: 300
      t.timestamps
    end
    add_review_indexes
  end

  def add_review_indexes
    add_index :crm_ai_audit_reviews, [:account_id, :report_date, :subject_type, :subject_id],
              unique: true, name: 'index_crm_ai_audit_reviews_on_subject_day'
    add_index :crm_ai_audit_reviews, [:account_id, :agent_id, :report_date], name: 'index_crm_ai_audit_reviews_on_agent_day'
  end
end
