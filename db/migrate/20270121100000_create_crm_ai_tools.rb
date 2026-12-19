# Tools of the AI agents (Agente de IA > Ferramentas): an API of another system
# that an agent may call while it answers. The secret (token or API key) is
# encrypted by Active Record and never leaves the server again.
# Each agent chooses its tools in tool_choices, part of its versioned configuration.
class CreateCrmAiTools < ActiveRecord::Migration[7.1]
  def change
    create_table :crm_ai_tools do |t|
      t.references :account, null: false, index: true, foreign_key: { on_delete: :cascade }
      t.string :kind, limit: 10, null: false, default: 'http'
      t.string :name, limit: 80, null: false
      t.text :description, null: false
      t.boolean :enabled, null: false, default: true
      t.string :http_method, limit: 10, null: false, default: 'GET'
      t.string :url, limit: 2048, null: false
      t.string :auth_type, limit: 10, null: false, default: 'none'
      t.string :auth_header_name, limit: 80
      t.text :secret
      t.string :secret_hint, limit: 4
      t.jsonb :parameters, null: false, default: []
      t.text :body_template
      t.timestamps
    end

    add_column :crm_ai_agents, :tool_choices, :jsonb, null: false, default: []
  end
end
