# O que um robô (AgentBot da conta) encontra no servidor MCP: ferramentas para
# atender conversas. O outro perfil é o de configuração dos agentes de IA
# (Mcp::AiAgents::Profile); nenhum dos dois vê as ferramentas do outro.
class Mcp::BotProfile
  MODULE = 'agent_bots'.freeze
  INSTRUCTIONS = 'Chatwoot inbox bot. Start with list_inboxes and list_conversations (status pending = the bot is in charge). ' \
                 'Read a conversation with get_conversation before replying with send_message. Use handoff_to_human when a ' \
                 'person must take over; after that, only private notes are allowed.'.freeze

  def initialize(bot)
    @bot = bot
  end

  def account
    @bot.account
  end

  def module_name
    MODULE
  end

  def instructions
    INSTRUCTIONS
  end

  def server_info
    { name: 'chatwoot', title: 'Chatwoot', version: Chatwoot.config[:version].to_s }
  end

  def definitions
    Mcp::ToolDefinitions::TOOLS
  end

  def tool?(name)
    Mcp::ToolDefinitions::NAMES.include?(name)
  end

  def runner
    Mcp::Tools.new(@bot)
  end

  def audit(tool, runner, success:, ip:)
    AuditLogs::Recorder.mcp_call(@bot, tool: tool, success: success, conversation_id: runner&.conversation_id, ip: ip)
  end
end
