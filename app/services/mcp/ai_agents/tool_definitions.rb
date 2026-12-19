# MCP tools of a configuration access (CrmAiMcpAccess) and the permission each one needs. The
# descriptions are read by the model of the client (Claude, Codex...), so they are in English.
module Mcp::AiAgents::ToolDefinitions
  Article = CrmKnowledgeItem

  def self.schema(...)
    Mcp::ToolDefinitions.schema(...)
  end

  def self.tool(name, description, input_schema, read_only: false, destructive: false)
    Mcp::ToolDefinitions.tool(name, description, input_schema, read_only: read_only).deep_merge(
      annotations: { destructiveHint: destructive }
    )
  end

  AGENT_ID = { type: 'integer', description: 'AI agent id, from list_ai_agents.' }.freeze
  ARTICLE_ID = { type: 'integer', description: 'Article id, from list_knowledge_articles.' }.freeze
  AGENT_REVISION = { type: 'string', description: 'The revision you got from the last read or change of this agent.' }.freeze
  ARTICLE_REVISION = { type: 'string', description: 'The revision you got from the last read or change of this article.' }.freeze
  PAGE = { type: 'integer', minimum: 1, default: 1 }.freeze

  CONFIG = Mcp::AiAgents::ToolFields::CONFIG
  MESSAGES = Mcp::AiAgents::ToolFields::MESSAGES

  READING = [
    tool('get_writing_guide',
         'How to write good instructions for these agents: what the system already adds to the prompt, what each tool of the agent ' \
         'does, and the limits. Read it before you write.', schema, read_only: true),
    tool('list_options',
         'What can be chosen in a configuration: providers with a key and their models, capabilities, teams, people and size limits. Also ' \
         'the inboxes with their agents and how many AI answers a conversation gets there (ai_reply_limit).', schema, read_only: true),
    tool('list_ai_agents', 'Lists the AI agents: name, role, whether it is on, inboxes, model and whether a draft waits.', schema,
         read_only: true),
    tool('get_ai_agent',
         'Reads one agent: the published configuration, the draft if there is one, the fields that change between them and the ' \
         'revision that every change needs.', schema({ agent_id: AGENT_ID }, ['agent_id']), read_only: true),
    tool('list_ai_agent_versions', 'History of the published configuration of an agent, newest first: who changed it and which fields.',
         schema({ agent_id: AGENT_ID }, ['agent_id']), read_only: true),
    tool('get_ai_agent_version', 'Reads the whole configuration of one version of an agent.',
         schema({ agent_id: AGENT_ID, number: { type: 'integer', description: 'Version number.' } }, %w[agent_id number]), read_only: true),
    tool('list_ai_runs',
         'What the agents did with each customer message, newest first, 25 per page: outcome, why it failed, tokens and estimated ' \
         'cost. Never has text of customers.',
         schema({ agent_id: AGENT_ID, failures_only: { type: 'boolean', default: false },
                  days: { type: 'integer', enum: [1, 7, 30, 90], description: 'Only the last days.' }, page: PAGE }), read_only: true),
    tool('get_ai_run', 'Reads one run with its steps: tools used, agents it passed through, model calls and cost. No customer text.',
         schema({ run_id: { type: 'integer' } }, ['run_id']), read_only: true),
    tool('list_knowledge_articles',
         'Lists the articles of the knowledge base, without their text. An agent reads all of them or only the ones chosen for it.',
         schema({ status: { type: 'string', enum: %w[on off all], default: 'all' } }), read_only: true),
    tool('list_knowledge_files',
         'Lists the files of the knowledge base (PDF, Word, spreadsheets...): name, whether it is on and ready. People send, turn on and ' \
         'delete files in Chatwoot; here you can only choose which ones an agent reads.', schema, read_only: true),
    tool('get_knowledge_article', 'Reads one article and the revision a change needs.',
         schema({ article_id: ARTICLE_ID }, ['article_id']), read_only: true)
  ].freeze

  DRAFTS = [
    tool('create_ai_agent',
         'Creates an agent, always turned off and without inboxes. An administrator links the inboxes and turns it on in Chatwoot.',
         schema(CONFIG, %w[name provider model])),
    tool('save_ai_agent_draft',
         'Saves changes in the draft of an agent. Send only the fields to change; the others stay as they are in the draft, or as ' \
         'published when there is no draft. Refused when somebody changed the agent after you read it.',
         schema({ agent_id: AGENT_ID, revision: AGENT_REVISION, **CONFIG }, %w[agent_id revision]))
  ].freeze

  ARTICLES = [
    tool('create_knowledge_article', 'Creates an article, turned off. The agents read it only after an administrator turns it on.',
         schema({ title: { type: 'string', maxLength: Article::MAX_TITLE }, content: { type: 'string', maxLength: Article::MAX_CONTENT } },
                %w[title content])),
    tool('update_knowledge_article',
         'Changes an article. The article the agents read stays as it is: the new text is saved as a new version, turned off, that ' \
         'takes its place when an administrator turns it on. Your own article that is still off is changed directly.',
         schema({ article_id: ARTICLE_ID, revision: ARTICLE_REVISION, title: { type: 'string', maxLength: Article::MAX_TITLE },
                  content: { type: 'string', maxLength: Article::MAX_CONTENT } }, %w[article_id revision]))
  ].freeze

  TESTING = [
    tool('test_ai_agent_draft',
         'Asks the agent, with its draft (or what is published when there is no draft), for one answer in a made-up conversation. ' \
         'Nothing is sent and no action is done. Each test is a real AI call paid by the account and counts in its monthly limit.',
         schema({ agent_id: AGENT_ID, messages: MESSAGES }, %w[agent_id messages]))
  ].freeze

  PUBLISHING = [
    tool('publish_ai_agent_draft',
         'Publishes the saved draft. If the agent is on, customers get the new configuration right away. Use it only when the person ' \
         'you work for asked to publish.', schema({ agent_id: AGENT_ID, revision: AGENT_REVISION }, %w[agent_id revision]), destructive: true),
    tool('set_inbox_ai_reply_limit',
         'Changes how many AI answers a conversation gets in one inbox, for every agent there; after them the conversation goes to a ' \
         'person. It counts right away, also in conversations that are going on. Use it only when the person you work for asked.',
         schema({ inbox_id: { type: 'integer', description: 'Inbox id, from list_options.' },
                  reply_limit: { type: 'integer', minimum: 1, maximum: 200, description: 'Checked again by the inbox (1 to 200).' },
                  previous_reply_limit: { type: 'integer', description: 'The ai_reply_limit you read in list_options. Refused when it changed.' } },
                %w[inbox_id reply_limit previous_reply_limit]), destructive: true)
  ].freeze

  # permission of the access (nil: always allowed) => tools
  GROUPS = { nil => READING, 'can_save_drafts' => DRAFTS, 'can_write_articles' => ARTICLES, 'can_test' => TESTING,
             'can_publish' => PUBLISHING }.freeze
  ALL = GROUPS.values.flatten.index_by { |item| item[:name] }.freeze
  NAMES = ALL.keys.freeze
  PERMISSION_OF = GROUPS.flat_map { |permission, tools| tools.map { |item| [item[:name], permission] } }.to_h.freeze

  def self.allowed_to(access)
    ALL.values.select { |item| allowed?(access, item[:name]) }
  end

  def self.allowed?(access, name)
    permission = PERMISSION_OF.fetch(name)
    permission.nil? || access[permission]
  end

  def self.read_only?(name)
    PERMISSION_OF.fetch(name).nil?
  end
end
