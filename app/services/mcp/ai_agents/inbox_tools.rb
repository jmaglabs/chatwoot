# Tools of Mcp::AiAgents::Tools for the inboxes: only how many AI answers a conversation gets there
# (inboxes.ai_reply_limit), like Inbox > AI agents and bots. Which agents answer in an inbox stays
# with a person.
module Mcp::AiAgents::InboxTools
  private

  def tool_set_inbox_ai_reply_limit
    inbox = @account.inboxes.find_by(id: @args['inbox_id'])
    raise Mcp::Tools::Error, 'Inbox not found in this account. See list_options.' if inbox.nil?

    @target = { inbox_id: inbox.id, inbox_name: inbox.name }
    inbox.with_lock { change_reply_limit(inbox) }
    { inbox_id: inbox.id, inbox_name: inbox.name, ai_reply_limit: inbox.ai_reply_limit }
  end

  # The audit of the call (Mcp::AiAgents::Profile#audit) records the change with the name of the access,
  # so the inbox does not record it again as made by nobody.
  def change_reply_limit(inbox)
    before = inbox.ai_reply_limit
    unless before == @args['previous_reply_limit']
      raise Mcp::Tools::Error, "The limit of this inbox is #{before} now, not #{@args['previous_reply_limit']}: somebody changed it after " \
                               'you read it, so nothing was saved. Ask the person you work for before you change it again.'
    end

    Inbox.without_auditing { inbox.update!(ai_reply_limit: @args['reply_limit']) }
    @target[:reply_limit] = [before, inbox.ai_reply_limit]
  end
end
