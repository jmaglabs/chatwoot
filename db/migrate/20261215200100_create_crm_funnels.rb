class CreateCrmFunnels < ActiveRecord::Migration[8.0]
  def change
    create_funnels
    create_stages
    create_members
    create_inboxes
    create_tasks
    create_stage_changes
  end

  private

  def create_funnels
    create_table :crm_funnels do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: false
      t.string :name, null: false, limit: 120
      t.text :description
      t.string :template, limit: 40
      t.boolean :auto_create_tasks, null: false, default: false
      t.boolean :auto_assign_task, null: false, default: false
      t.boolean :auto_assign_conversation, null: false, default: false
      t.boolean :resolve_conversation_on_task_done, null: false, default: false
      t.boolean :win_task_on_conversation_resolved, null: false, default: false
      t.references :last_assigned_user, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
      t.timestamps

      t.index 'account_id, lower((name)::text)', unique: true, name: 'index_crm_funnels_on_account_id_and_lower_name'
    end
  end

  def create_stages
    create_table :crm_funnel_stages do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :funnel, null: false, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }, index: false
      t.string :name, null: false, limit: 80
      t.string :color, null: false, default: '#64748B', limit: 7
      t.integer :position, null: false, default: 0
      t.integer :kind, null: false, default: 0
      t.timestamps

      t.index [:funnel_id, :position]
      t.index :funnel_id, unique: true, where: 'kind = 1', name: 'index_crm_funnel_stages_one_won_per_funnel'
      t.index :funnel_id, unique: true, where: 'kind = 2', name: 'index_crm_funnel_stages_one_lost_per_funnel'
    end
  end

  def create_members
    create_table :crm_funnel_members do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :funnel, null: false, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }, index: false
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps

      t.index [:funnel_id, :user_id], unique: true
    end
  end

  def create_inboxes
    create_table :crm_funnel_inboxes do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :funnel, null: false, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }, index: false
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.timestamps

      t.index [:funnel_id, :inbox_id], unique: true
    end
  end

  def create_tasks
    create_table :crm_tasks do |t|
      add_task_references(t)
      t.string :title, null: false, limit: 255
      t.text :description
      t.integer :priority
      t.datetime :due_at
      t.integer :position, null: false, default: 0
      t.datetime :stage_entered_at, null: false
      t.datetime :closed_at
      t.timestamps

      t.index [:stage_id, :position]
      t.index [:funnel_id, :conversation_id], unique: true, where: 'conversation_id IS NOT NULL',
                                              name: 'index_crm_tasks_on_funnel_id_and_conversation_id'
    end
  end

  def add_task_references(table)
    table.references :account, null: false, foreign_key: { on_delete: :cascade }
    table.references :funnel, null: false, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }
    table.references :stage, null: false, foreign_key: { to_table: :crm_funnel_stages }, index: false
    table.references :conversation, foreign_key: { on_delete: :nullify }
    table.references :contact, foreign_key: { on_delete: :nullify }
    table.references :assignee, foreign_key: { to_table: :users, on_delete: :nullify }
    table.references :created_by, foreign_key: { to_table: :users, on_delete: :nullify }, index: false
  end

  # Append-only history: changed_at is the only timestamp it needs.
  def create_stage_changes
    create_table :crm_task_stage_changes do |t| # rubocop:disable Rails/CreateTableWithTimestamps
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :task, null: false, foreign_key: { to_table: :crm_tasks, on_delete: :cascade }, index: false
      t.references :funnel, null: false, foreign_key: { to_table: :crm_funnels, on_delete: :cascade }, index: false
      t.references :from_stage, foreign_key: { to_table: :crm_funnel_stages, on_delete: :nullify }, index: false
      t.references :to_stage, null: false, foreign_key: { to_table: :crm_funnel_stages, on_delete: :cascade }
      t.references :user, foreign_key: { on_delete: :nullify }, index: false
      t.datetime :changed_at, null: false

      t.index [:task_id, :changed_at]
      t.index [:funnel_id, :changed_at]
    end
  end
end
