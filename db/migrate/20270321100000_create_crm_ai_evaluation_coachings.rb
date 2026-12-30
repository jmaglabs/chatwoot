class CreateCrmAiEvaluationCoachings < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_ai_evaluation_coachings do |t|
      t.references :account, null: false, foreign_key: { on_delete: :cascade }
      t.references :user, null: false, foreign_key: { on_delete: :cascade }
      t.jsonb :suggestions, null: false, default: []
      t.datetime :requested_at
      t.datetime :generated_at
      t.bigint :last_review_id
      t.integer :ratings_count, null: false, default: 0
      t.string :error_code
      t.timestamps
    end

    add_index :crm_ai_evaluation_coachings, [:account_id, :user_id], unique: true
  end
end
