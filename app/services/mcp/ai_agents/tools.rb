# Runs the MCP tools of a configuration access (CrmAiMcpAccess): everything inside its account, only
# what it is allowed to, and every change of an agent goes through Crm::AiAgents::Versions like the
# ones made on the screen. It never turns an agent on or off, links inboxes, deletes anything, or
# reads provider keys, spending limits, conversations or contacts. Of an inbox it changes only how many
# AI answers a conversation gets there, with the permission to publish.
class Mcp::AiAgents::Tools
  include Mcp::AiAgents::AgentTools
  include Mcp::AiAgents::RunTools
  include Mcp::AiAgents::ArticleTools
  include Mcp::AiAgents::InboxTools

  Error = Mcp::Tools::Error

  # What the last call touched, for the audit log: ids and the agent name, never texts.
  attr_reader :target

  def initialize(access)
    @access = access
    @account = access.account
    @target = {}
  end

  # The answers are for an AI that works in English, whatever the language of the account.
  def call(name, arguments)
    I18n.with_locale(:en) do
      ensure_allowed!(name)
      @args = Mcp::AiAgents::Arguments.check!(name, arguments)
      send(:"tool_#{name}")
    end
  rescue ActiveRecord::RecordInvalid => e
    raise Error, e.record.errors.map(&:message).uniq.join(' ')
  end

  private

  def ensure_allowed!(name)
    return if Mcp::AiAgents::ToolDefinitions.allowed?(@access, name)

    raise Error, 'This access is not allowed to do that. An administrator can change its permissions in Chatwoot, under AI agents > ' \
                 'Configure with an external AI.'
  end

  def tool_get_writing_guide
    Mcp::AiAgents::WritingGuide.new(@account).to_h
  end

  def tool_list_options
    Mcp::AiAgents::Options.new(@account).to_h
  end

  def outdated!(what)
    raise Error, "This #{what} changed after you read it, so nothing was saved. Read it again, keep what the other person did and " \
                 'send your change with the new revision.'
  end
end
