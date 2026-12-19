# How many answers the AI gives in a conversation is now a setting of the inbox,
# for the whole conversation, whichever agent answers. Each inbox starts with the
# limit of the agent that answers first in it, so nothing changes for who already
# uses it. The old column of the agents stays, unused.
class AddAiReplyLimitToInboxes < ActiveRecord::Migration[7.1]
  def up
    add_column :inboxes, :ai_reply_limit, :integer, null: false, default: 20
    # Same order as CrmAiAgent.active_for: agents that are on, triage, the oldest.
    execute(<<~SQL.squish)
      UPDATE inboxes SET ai_reply_limit = first_agents.reply_limit
      FROM (
        SELECT DISTINCT ON (links.inbox_id) links.inbox_id, agents.max_replies_per_conversation AS reply_limit
        FROM crm_ai_agent_inboxes links
        JOIN crm_ai_agents agents ON agents.id = links.crm_ai_agent_id
        ORDER BY links.inbox_id, agents.enabled DESC, (agents.role = 'triage') DESC, agents.id
      ) first_agents
      WHERE first_agents.inbox_id = inboxes.id AND inboxes.ai_reply_limit <> first_agents.reply_limit
    SQL
  end

  def down
    remove_column :inboxes, :ai_reply_limit
  end
end
