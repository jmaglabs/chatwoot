# Atendimento > Comentários do Instagram > Automações: what to answer by itself to who comments, and each time it did.
class CreateInstagramCommentAutomations < ActiveRecord::Migration[7.1]
  def change
    create_table :instagram_comment_automations do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :inbox, null: false, foreign_key: { on_delete: :cascade }
      t.string :name, null: false, limit: 100
      # When it was turned on; nil while it is off.
      t.datetime :enabled_at
      # Every post, also the next ones; or only the chosen ones.
      t.boolean :all_posts, null: false, default: false
      t.bigint :post_ids, array: true, null: false, default: []
      t.string :match_type, null: false, limit: 20
      t.string :keywords, array: true, null: false, default: []
      # Once per person, or once per person in each post.
      t.boolean :once_per_post, null: false, default: false
      t.text :public_replies, array: true, null: false, default: []
      t.text :direct_text
      t.jsonb :direct_buttons, null: false, default: []
      t.timestamps
    end

    create_runs
  end

  private

  def create_runs
    create_table :instagram_comment_automation_runs do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :automation, null: false, foreign_key: { to_table: :instagram_comment_automations, on_delete: :cascade }, index: false
      t.references :instagram_comment, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.references :conversation, foreign_key: { on_delete: :nullify }
      t.string :person_external_id, null: false
      t.datetime :direct_sent_at
      t.datetime :public_replied_at
      t.datetime :finished_at
      t.string :error_code, limit: 60
      t.integer :attempts, null: false, default: 0
      t.timestamps
    end
    add_index :instagram_comment_automation_runs, [:automation_id, :person_external_id], name: 'index_instagram_automation_runs_on_person'
    add_index :instagram_comment_automation_runs, [:automation_id, :created_at], name: 'index_instagram_automation_runs_on_created_at'
  end
end
