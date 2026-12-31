# What happens to the chosen articles and files of the agents when the base changes.
module CrmAiAgentKnowledge
  extend ActiveSupport::Concern

  module ClassMethods
    # An article or file that was deleted leaves the choices. An agent left with
    # nothing stays without a base: it never starts reading all of it.
    def forget_knowledge(account_id, column, id)
      column = connection.quote_column_name(column)
      chosen = where(account_id: account_id).where("#{column} @> ARRAY[?]::bigint[]", id)
      chosen.update_all(["#{column} = array_remove(#{column}, ?)", id]) # rubocop:disable Rails/SkipsModelValidations
    end

    # The new version of an article takes the place of the old one in the agents that chose it, and
    # in their drafts: turning it on must not leave them without that article. A change of what is
    # published goes to the history, in the name of who turned the article on.
    def replace_knowledge_item(account_id, old_id, new_id)
      swap = ->(ids) { ids.include?(old_id) ? ((ids - [old_id]) | [new_id]).sort : ids }
      where(account_id: account_id).where("knowledge_item_ids @> ARRAY[:id]::bigint[] OR draft -> 'knowledge_item_ids' @> :json::jsonb",
                                          id: old_id, json: [old_id].to_json).lock.find_each do |agent|
        draft = agent.draft&.merge('knowledge_item_ids' => swap.call(Array(agent.draft['knowledge_item_ids'])))
        swapped = { knowledge_item_ids: swap.call(agent.knowledge_item_ids), draft: draft }
        next agent.update_columns(swapped) if swapped[:knowledge_item_ids] == agent.knowledge_item_ids # rubocop:disable Rails/SkipsModelValidations

        Crm::AiAgents::Versions.new(agent, user: Current.user).change_with_draft!('article_replaced') { agent.update_columns(swapped) } # rubocop:disable Rails/SkipsModelValidations
      end
    end

    # A file that became articles: the agents that had chosen it read the articles instead, also in their drafts.
    # `agents` were read before the file was erased (erasing takes it out of the published choice).
    def replace_knowledge_file(agents, file_id, item_ids)
      agents.each do |before|
        agent = find(before.id)
        if before.knowledge_file_ids.include?(file_id)
          Crm::AiAgents::Versions.new(agent, user: Current.user).change_with_draft!('file_converted') do
            agent.update_columns(knowledge_item_ids: (agent.knowledge_item_ids | item_ids).sort) # rubocop:disable Rails/SkipsModelValidations
          end
        end
        swap_draft_file(agent, file_id, item_ids)
      end
    end

    private

    def swap_draft_file(agent, file_id, item_ids)
      draft = agent.draft
      return unless Array(draft&.fetch('knowledge_file_ids', nil)).include?(file_id)

      agent.update_columns(draft: draft.merge('knowledge_file_ids' => draft['knowledge_file_ids'] - [file_id], # rubocop:disable Rails/SkipsModelValidations
                                              'knowledge_item_ids' => (Array(draft['knowledge_item_ids']) | item_ids).sort))
    end
  end
end
