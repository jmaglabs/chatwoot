# Chatbots: the flow an administrator draws (draft and published versions), the
# inboxes where it answers and where each conversation is in it. `payload` of the
# outbound queue carries what a message has besides its text (menu options).
class CreateCrmChatbots < ActiveRecord::Migration[8.0]
  def change
    create_chatbots
    create_versions
    create_inboxes
    create_runs
    add_column :crm_outbound_messages, :payload, :jsonb, null: false, default: {}
  end

  private

  def create_chatbots
    create_table :crm_chatbots do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, limit: 80, null: false
      t.string :description, limit: 300
      t.boolean :enabled, null: false, default: true
      # nil: there is nothing to publish.
      t.jsonb :draft
      t.datetime :draft_saved_at
      t.references :draft_saved_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.bigint :published_version_id
      t.timestamps

      t.index 'account_id, lower(name)', unique: true, name: 'index_crm_chatbots_on_account_and_lower_name'
    end
  end

  def create_versions
    create_table :crm_chatbot_versions do |t|
      t.references :chatbot, null: false, foreign_key: { to_table: :crm_chatbots, on_delete: :cascade }, index: false
      t.integer :number, null: false
      t.jsonb :flow, null: false
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.datetime :created_at, null: false

      t.index [:chatbot_id, :number], unique: true
    end
  end

  def create_inboxes
    create_table :crm_chatbot_inboxes do |t|
      t.references :chatbot, null: false, foreign_key: { to_table: :crm_chatbots, on_delete: :cascade }, index: false
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps

      t.index [:chatbot_id, :inbox_id], unique: true
    end
  end

  def create_runs
    create_table :crm_chatbot_runs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :chatbot, null: false, foreign_key: { to_table: :crm_chatbots, on_delete: :cascade }, index: false
      t.references :version, foreign_key: { to_table: :crm_chatbot_versions, on_delete: :nullify }
      t.references :conversation, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.integer :status, null: false, default: 0
      t.string :end_reason, limit: 60
      t.jsonb :state, null: false, default: {}
      # The last customer message the chatbot read: the same message never counts twice.
      t.bigint :last_message_id
      t.datetime :wake_at
      t.datetime :ended_at
      # The AI agent goes on from here until the conversation is resolved.
      t.boolean :ai_in_charge, null: false, default: false
      t.timestamps
    end
    add_run_indexes
  end

  def add_run_indexes
    add_index :crm_chatbot_runs, :conversation_id, unique: true, where: 'status = 0', name: 'index_crm_chatbot_runs_one_active_per_conversation'
    add_index :crm_chatbot_runs, [:conversation_id, :created_at]
    add_index :crm_chatbot_runs, [:chatbot_id, :created_at]
    add_index :crm_chatbot_runs, [:status, :wake_at]
  end
end
