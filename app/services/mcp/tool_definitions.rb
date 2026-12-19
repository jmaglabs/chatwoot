# Ferramentas que o servidor MCP oferece a um robô (Configurações > Robôs).
# Cada robô só enxerga as caixas em que está conectado; as descrições são
# lidas pelo modelo do cliente (Claude, Codex etc.), por isso ficam em inglês.
module Mcp::ToolDefinitions
  CONVERSATION_ID = { type: 'integer', description: 'Conversation number shown in Chatwoot (display id).' }.freeze
  CONTACT_ID = { type: 'integer', description: 'Contact id.' }.freeze
  CONTENT = { type: 'string', minLength: 1, maxLength: 10_000 }.freeze
  STRING_LIST = { type: 'array', items: { type: 'string' } }.freeze

  def self.schema(properties = {}, required = [])
    { type: 'object', properties: properties, required: required, additionalProperties: false }
  end

  def self.tool(name, description, input_schema, read_only: false)
    { name: name, description: description, inputSchema: input_schema,
      annotations: { readOnlyHint: read_only, destructiveHint: false, openWorldHint: false } }
  end

  TOOLS = [
    tool('list_inboxes', 'Lists the inboxes this bot is connected to.', schema, read_only: true),
    tool('list_conversations',
         'Lists conversations of the connected inboxes, newest activity first, 25 per page. ' \
         'Status "pending" means the bot is in charge; "open" means a human is in charge.',
         schema({ inbox_id: { type: 'integer' },
                  status: { type: 'string', enum: %w[pending open snoozed resolved all], default: 'pending' },
                  page: { type: 'integer', minimum: 1, default: 1 } }), read_only: true),
    tool('get_conversation',
         'Reads a conversation and its latest messages (oldest first). Use before_message_id to read older ones. ' \
         'Private notes are left out when the account does not let bots read them.',
         schema({ conversation_id: CONVERSATION_ID,
                  limit: { type: 'integer', minimum: 1, maximum: 50, default: 20 },
                  before_message_id: { type: 'integer' } }, %w[conversation_id]), read_only: true),
    tool('send_message',
         'Sends a reply to the customer. Only works while the conversation is pending (the bot is in charge); ' \
         'after a handoff a human answers and the bot may only add private notes.',
         schema({ conversation_id: CONVERSATION_ID, content: CONTENT }, %w[conversation_id content])),
    tool('add_private_note', 'Adds a private note that only the team sees.',
         schema({ conversation_id: CONVERSATION_ID, content: CONTENT }, %w[conversation_id content])),
    tool('update_labels',
         'Adds or removes conversation labels. Only labels that already exist in the account and are used on ' \
         'conversations (not the ones only for contacts) can be added.',
         schema({ conversation_id: CONVERSATION_ID, add: STRING_LIST, remove: STRING_LIST }, %w[conversation_id])),
    tool('list_handoff_targets', 'Lists the teams and agents that can receive a conversation of an inbox.',
         schema({ inbox_id: { type: 'integer' } }, %w[inbox_id]), read_only: true),
    tool('handoff_to_human',
         'Hands a pending conversation to a human: it becomes open and the bot stops replying. ' \
         'Optionally picks a team and/or agent (see list_handoff_targets) and leaves a private note. ' \
         'Refused when the conversation is already with a human.',
         schema({ conversation_id: CONVERSATION_ID, team_id: { type: 'integer' }, assignee_id: { type: 'integer' },
                  note: CONTENT }, %w[conversation_id])),
    tool('get_contact', 'Reads a contact that has a conversation in one of the connected inboxes.',
         schema({ contact_id: CONTACT_ID }, %w[contact_id]), read_only: true),
    tool('update_contact',
         'Updates name, email, phone (E.164, e.g. +5511999998888) and/or custom attributes (merged) of a contact ' \
         'that has a conversation in one of the connected inboxes.',
         schema({ contact_id: CONTACT_ID, name: { type: 'string', maxLength: 255 }, email: { type: 'string' },
                  phone_number: { type: 'string' }, custom_attributes: { type: 'object' } }, %w[contact_id]))
  ].freeze

  NAMES = TOOLS.pluck(:name).freeze
end
