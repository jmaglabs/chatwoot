# The bigger arguments of the configuration tools (Mcp::AiAgents::ToolDefinitions).
module Mcp::AiAgents::ToolFields
  Agent = CrmAiAgent

  # The fields of Crm::AiAgents::Config an external AI can write. Not its inboxes: a person decides
  # where it works.
  # The lists take as many ids as there can be of that thing in the account.
  CONFIG = {
    name: { type: 'string', maxLength: 80, description: 'Shown to customers as the sender and used in the prompt ("You are {name}").' },
    provider: { type: 'string', enum: [Crm::Ai::AccountProvider::ACCOUNT, *Crm::Ai::AccountProvider::PROVIDERS],
                description: 'account: the main AI of the account, without a model, when it has one; else a provider with a key (list_options).' },
    model: { type: %w[string null], maxLength: 120, description: 'Model id of that provider (list_options); none with the provider account.' },
    routing_description: { type: %w[string null], maxLength: Agent::MAX_ROUTING_DESCRIPTION,
                           description: 'When other agents and routers should send a conversation to this one.' },
    instructions: { type: %w[string null], maxLength: Agent::MAX_INSTRUCTIONS,
                    description: 'How the agent talks and acts; facts go in articles. The whole text: it replaces the current one.' },
    knowledge_scope: { type: 'string', enum: Agent::KNOWLEDGE_SCOPES,
                       description: 'all: every article and file that is on, also the ones added later. selected: only the ones chosen below.' },
    knowledge_item_ids: { type: 'array', items: { type: 'integer' }, maxItems: CrmKnowledgeItem::MAX_PER_ACCOUNT,
                          description: 'Articles this agent reads (list_knowledge_articles). Only together with knowledge_scope selected.' },
    knowledge_file_ids: { type: 'array', items: { type: 'integer' }, maxItems: CrmKnowledgeItem::MAX_PER_ACCOUNT,
                          description: 'Files this agent reads (list_knowledge_files). Only together with knowledge_scope selected.' },
    capabilities: { type: 'array', items: { type: 'string', enum: Agent::CAPABILITIES },
                    description: 'What the agent may do (list_options explains each one). handoff is always on.' },
    handoff_team_id: { type: %w[integer null], description: 'Team that receives the conversation when the agent passes it to a person.' },
    handoff_assignee_id: { type: %w[integer null], description: 'Person that receives the conversation when the agent passes it on.' },
    handoff_message: { type: %w[string null], maxLength: Agent::MAX_HANDOFF_MESSAGE,
                       description: 'Sent to the customer when the conversation goes to a person.' },
    hear_audio: { type: 'boolean',
                  description: 'The agent reads the audios of the customer, transcribed. Needs a provider that takes audio (list_options).' },
    see_images: { type: 'boolean',
                  description: 'The agent sees the photos of the customer. Needs a model that takes images (list_options).' },
    read_pdfs: { type: 'boolean',
                 description: 'The agent reads the PDFs of the customer. A scanned one needs a model that takes images (list_options).' },
    see_videos: { type: 'boolean',
                  description: 'The agent sees a few still frames of the videos of the customer and reads what is said in them. Needs a model ' \
                               'that takes images (list_options); the sound is heard only by a provider that takes audio. Off by default.' },
    schedule: { type: %w[array null], minItems: Crm::AiAgents::Schedule::DAYS, maxItems: Crm::AiAgents::Schedule::DAYS,
                items: { type: %w[object null], additionalProperties: false, required: %w[start end],
                         properties: { start: { type: 'string', pattern: '^([01][0-9]|2[0-3]):[0-5][0-9]$' },
                                       end: { type: 'string', pattern: '^([01][0-9]|2[0-3]):[0-5][0-9]$' } } },
                description: 'When the agent answers, in the time zone of the account: 7 days, Sunday first, null for a closed day. ' \
                             'An end not after the start ends the next day; 00:00-00:00 is the whole day. null: always.' },
    closed_on_holidays: { type: 'boolean', description: 'The agent does not answer on Brazilian national holidays.' },
    out_of_hours_message: { type: %w[string null], maxLength: Agent::MAX_OUT_OF_HOURS_MESSAGE,
                            description: 'Sent once when a customer writes while the agent is closed; it answers at the next opening.' },
    filters: { type: 'object', additionalProperties: false,
               properties: Crm::AiAgents::EntryFilter::LISTS.index_with do |list|
                 { type: 'array', maxItems: Crm::AiAgents::EntryFilter::MAX_ITEMS,
                   items: { type: list.end_with?('_ids') ? 'integer' : 'string' } }
               end,
               description: 'Which new conversations the agent takes: keywords, include_labels, exclude_labels, include_funnel_ids, ' \
                            'exclude_funnel_ids. Each list that is filled must match; an exclusion wins. Not used for conversations ' \
                            'that a router or another agent passed. {}: all.' },
    route_agent_ids: { type: 'array', items: { type: 'integer' }, maxItems: Mcp::AiAgents::AgentTools::MAX_AGENTS,
                       description: 'Agents this one may pass a conversation to.' },
    consult_agent_ids: { type: 'array', items: { type: 'integer' }, maxItems: Agent::MAX_CONSULT_AGENTS,
                         description: 'Agents this one may ask a question while it answers; it still writes to the customer. [] : none.' }
  }.freeze

  MESSAGES = {
    type: 'array', minItems: 1, maxItems: Crm::AiAgents::TestRun::MAX_MESSAGES,
    description: 'Made-up conversation, oldest first; the last message is from the customer (role user). Never use data of a real customer.',
    items: { type: 'object', required: %w[role content], additionalProperties: false,
             properties: { role: { type: 'string', enum: %w[user assistant] },
                           content: { type: 'string', maxLength: Crm::AiAgents::TestRun::MAX_CHARS } } }
  }.freeze
end
