# An AI agent has no knowledge text of its own any more: it reads the knowledge
# base, all of it or what was chosen. The text agents had becomes articles that
# only that agent reads. The old column and the old versions stay as they were.
class AddKnowledgeChoiceToCrmAiAgents < ActiveRecord::Migration[7.1]
  MAX_CONTENT = 4_000
  BREAKS = ["\n\n", "\n", ' '].freeze

  def up
    change_table :crm_ai_agents, bulk: true do |t|
      t.string :knowledge_scope, limit: 20, null: false, default: 'all'
      t.bigint :knowledge_item_ids, array: true, null: false, default: []
      t.bigint :knowledge_file_ids, array: true, null: false, default: []
    end
    # The article that belongs to one agent never becomes everybody's by itself:
    # deleting the agent in the app turns it off first (CrmAiAgent).
    add_reference :crm_knowledge_items, :crm_ai_agent, foreign_key: { on_delete: :cascade }
    keep_old_texts
  end

  def down
    # Without the column everybody would read them.
    execute('UPDATE crm_knowledge_items SET active = FALSE WHERE crm_ai_agent_id IS NOT NULL')
    remove_reference :crm_knowledge_items, :crm_ai_agent, foreign_key: { on_delete: :cascade }
    change_table :crm_ai_agents, bulk: true do |t|
      t.remove :knowledge_scope, :knowledge_item_ids, :knowledge_file_ids
    end
  end

  private

  def keep_old_texts
    select_rows("SELECT id, account_id, name, knowledge, draft->>'knowledge' FROM crm_ai_agents").each do |id, account_id, name, text, draft|
      text = text.to_s.strip
      draft = draft.to_s.strip
      save_articles(id, account_id, "Conhecimento de #{name}", text, active: true)
      save_articles(id, account_id, "Rascunho de conhecimento de #{name}", draft, active: false) if draft != text
    end
  end

  def save_articles(agent_id, account_id, title, text, active:)
    parts = split(text)
    parts.each.with_index(1) do |part, number|
      full_title = parts.one? ? title : "#{title} (#{number} de #{parts.size})"
      execute(<<~SQL.squish)
        INSERT INTO crm_knowledge_items (account_id, crm_ai_agent_id, title, content, active, source, created_at, updated_at)
        VALUES (#{account_id.to_i}, #{agent_id.to_i}, #{quote(full_title)}, convert_from(decode('#{part.unpack1('H*')}', 'hex'), 'UTF8'),
                #{active ? 'TRUE' : 'FALSE'}, 'manual', NOW(), NOW())
      SQL
    end
  end

  # Cuts at the end of a paragraph, of a line or of a word, whichever comes first.
  def split(text)
    parts = []
    while text.length > MAX_CONTENT
      cut = BREAKS.filter_map { |mark| text.rindex(mark, MAX_CONTENT) }.find { |at| at > MAX_CONTENT / 2 } || MAX_CONTENT
      parts << text[0...cut].strip
      text = text[cut..].strip
    end
    parts << text if text.present?
    parts
  end
end
