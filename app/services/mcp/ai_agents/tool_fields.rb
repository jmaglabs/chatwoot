# The bigger arguments of the configuration tools (Mcp::AiAgents::ToolDefinitions).
module Mcp::AiAgents::ToolFields
  Agent = CrmAiAgent

  # The fields of Crm::AiAgents::Config, the same a person has on the screen.
  CONFIG = {
    name: { type: 'string', maxLength: 80, description: 'Shown to customers as the sender and used in the prompt ("You are {name}").' },
    role: { type: 'string', enum: Agent::ROLES,
            description: 'triage answers first in an inbox and passes the conversation on; an inbox has at most one.' },
    provider: { type: 'string', enum: Crm::Ai::AccountProvider::PROVIDERS, description: 'Only a provider with a key (list_options).' },
    model: { type: 'string', maxLength: 120, description: 'Model id of that provider (list_options).' },
    routing_description: { type: %w[string null], maxLength: Agent::MAX_ROUTING_DESCRIPTION,
                           description: 'When other agents should pass a conversation to this one.' },
    instructions: { type: %w[string null], maxLength: Agent::MAX_INSTRUCTIONS,
                    description: 'How the agent behaves. The whole text: it replaces the current one.' },
    knowledge: { type: %w[string null], maxLength: Agent::MAX_KNOWLEDGE,
                 description: 'Facts only this agent needs. The whole text: it replaces the current one.' },
    capabilities: { type: 'array', items: { type: 'string', enum: Agent::CAPABILITIES },
                    description: 'What the agent may do (list_options explains each one). handoff is always on.' },
    handoff_team_id: { type: %w[integer null], description: 'Team that receives the conversation when the agent passes it to a person.' },
    handoff_assignee_id: { type: %w[integer null], description: 'Person that receives the conversation when the agent passes it on.' },
    handoff_message: { type: %w[string null], maxLength: Agent::MAX_HANDOFF_MESSAGE,
                       description: 'Sent to the customer when the conversation goes to a person.' },
    max_replies_per_conversation: { type: 'integer', minimum: 1, maximum: 200,
                                    description: 'After this many answers the conversation goes to a person.' },
    route_agent_ids: { type: 'array', items: { type: 'integer' }, description: 'Agents this one may pass a conversation to.' }
  }.freeze

  MESSAGES = {
    type: 'array', minItems: 1, maxItems: Crm::AiAgents::TestRun::MAX_MESSAGES,
    description: 'Made-up conversation, oldest first; the last message is from the customer (role user). Never use data of a real customer.',
    items: { type: 'object', required: %w[role content], additionalProperties: false,
             properties: { role: { type: 'string', enum: %w[user assistant] },
                           content: { type: 'string', maxLength: Crm::AiAgents::TestRun::MAX_CHARS } } }
  }.freeze
end
