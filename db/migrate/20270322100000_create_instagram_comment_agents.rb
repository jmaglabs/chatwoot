# The comment agent of each account (Agentes), born off, and what "Responder todos com IA"
# keeps in each comment so that none is tried twice.
class CreateInstagramCommentAgents < ActiveRecord::Migration[7.1]
  def change
    create_table :instagram_comment_agents do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }, index: { unique: true }
      t.boolean :enabled, null: false, default: false
      t.text :instructions
      t.string :team_topics, array: true, null: false, default: %w[complaint price]
      t.string :knowledge_scope, limit: 20, null: false, default: 'all'
      t.bigint :knowledge_item_ids, array: true, null: false, default: []
      t.bigint :knowledge_file_ids, array: true, null: false, default: []
      t.timestamps
    end

    change_table :instagram_comments, bulk: true do |t|
      t.datetime :ai_tried_at
      t.string :ai_note, limit: 30
    end
  end
end
