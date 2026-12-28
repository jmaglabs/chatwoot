# The AI of the account writes the public reply: as a suggestion that someone approves, or by itself.
class AddAiToInstagramCommentAutomations < ActiveRecord::Migration[7.1]
  def change
    change_table :instagram_comment_automations, bulk: true do |t|
      # off, suggest or auto.
      t.string :ai_mode, null: false, default: 'off', limit: 20
      t.text :ai_instructions
      t.integer :ai_daily_limit, null: false, default: 50
      # What the AI leaves to the team.
      t.string :ai_human_topics, array: true, null: false, default: %w[complaint price offense]
    end

    change_table :instagram_comment_automation_runs, bulk: true do |t|
      t.datetime :ai_asked_at
      t.text :ai_reply
      t.boolean :needs_approval, null: false, default: false
      t.references :approved_by, foreign_key: { to_table: :users, on_delete: :nullify }
    end
  end
end
