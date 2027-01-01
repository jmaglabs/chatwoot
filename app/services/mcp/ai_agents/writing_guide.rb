# How to write instructions for our agents, for an external AI. What the system adds is not written
# here by hand: the example comes out of Crm::AiAgents::Prompt, and the tools are described by their
# own classes, so the guide stays true when they change.
class Mcp::AiAgents::WritingGuide
  # What each capability gives the agent.
  CAPABILITIES = {
    'handoff' => 'Passes the conversation to a person (team or person of the configuration) with a summary. Always on.',
    'move_card' => 'Moves the card of the conversation in the sales funnels linked to the inbox, creating it when there is none. The ' \
                   'stages and their ids go in the prompt.',
    'open_case' => 'Opens a support case for the team, at most one open per conversation, and goes on answering the customer. It also ' \
                   'covers what the agent must confirm with the team before answering, instead of a handoff; while the case is open, ' \
                   'add_to_case writes in it what the customer asks anew.',
    'schedule_followup' => 'Starts or stops one of the follow-ups (automatic message sequences) that are on in the account. Their names ' \
                           'and ids go in the prompt.',
    'create_reminder' => 'Creates a reminder for the person of handoff_assignee_id to come back to the conversation at a date and time; ' \
                         'it is cancelled when the customer writes. Without that person it is not offered.',
    'add_label' => 'Adds one of the labels of the account (up to 30, listed in the prompt) to the conversation. Never creates nor ' \
                   'removes one.'
  }.freeze
  TOOLS = [Crm::AiAgents::HandoffTool, Crm::AiAgents::TransferTool, Crm::AiAgents::ConsultTool, Crm::AiAgents::MoveCardTool,
           Crm::AiAgents::OpenCaseTool, Crm::AiAgents::CaseNoteTool, Crm::AiAgents::CaseAnswerTool, Crm::AiAgents::StartFollowupTool,
           Crm::AiAgents::CancelFollowupTool, Crm::AiAgents::CreateReminderTool, Crm::AiAgents::AddLabelTool].freeze
  # Stand-ins of the example, in the places the administrator fills in.
  NAME = '{name}'.freeze
  INSTRUCTIONS = '{your instructions}'.freeze
  Target = Struct.new(:id, :name, :routing_description)
  NoContext = Struct.new(:sections)

  TIPS = [
    'Instructions say how the agent talks and acts. Facts (prices, policies, opening hours, deadlines) go in the knowledge base, as ' \
    'articles: one subject per article, with a title made of words customers use. Do not copy facts into the instructions.',
    'Leave knowledge_scope on all unless the agent must not see part of the base. With selected, what is added later does not enter by ' \
    'itself, and what is not chosen does not exist for that agent.',
    'Write the instructions in the language of the administrator, in short direct sentences or lists. Say what to do, not only what ' \
    'to avoid.',
    'Do not repeat what the system already adds: who the agent is, answering in the language of the customer, being brief and polite, ' \
    'not inventing, and calling the handoff tool.',
    'Say what this agent is for, the tone, what to ask before answering, the order of the steps, and exactly when to pass to a person.',
    'Name the situation, not the tool id: "when the customer asks for a refund, open a case". Ids of stages and follow-ups come in the ' \
    'prompt by themselves and may change.',
    'Only promise what the agent can do: an action works only if its capability is on. It cannot look anything up outside this prompt, ' \
    'open links, send files or see other conversations.',
    'The routing_description of an agent decides when other agents pass it a conversation, and is the first text of its subject in a ' \
    'router: write there the subjects it takes care of.',
    'Audios, photos, PDFs and videos of the customer are read only with hear_audio, see_images, read_pdfs and see_videos on, by a provider ' \
    'and model that take them (takes_audio in list_options). When one cannot be read, a person is called: do not write instructions about it.',
    'schedule and closed_on_holidays decide when the agent answers; out of hours it sends out_of_hours_message once and answers at ' \
    'the next opening. Do not write opening hours in the instructions to make the agent stay quiet.',
    'Never put passwords, keys or data of a customer in instructions or articles.',
    'After a change, read the runs that failed and, if you are allowed to, test the draft with a few made-up messages before you say ' \
    'that it is ready.'
  ].freeze

  def initialize(account)
    @account = account
  end

  def to_h
    { prompt_the_system_builds: example_prompt, sections_added_when_there_is_something: added_sections, agent_tools: agent_tools,
      behavior: behavior, tips: TIPS }
  end

  private

  def example_prompt
    agent = CrmAiAgent.new(account: @account, name: NAME, instructions: INSTRUCTIONS)
    targets = [Target.new(12, '{another agent}', '{its routing_description}')]
    Crm::AiAgents::Prompt.new(agent: agent, actions: Crm::AiAgents::TestActions.new(agent: agent, inbox_ids: []),
                              context: NoContext.new([]), targets: targets).request([])[:system]
  end

  def added_sections # rubocop:disable Metrics/MethodLength
    [
      '"Agents you can pass to": only with route_agent_ids of agents that are on.',
      '"Colleagues you can ask": only with consult_agent_ids of agents that are on. The agent asks at most one question per ' \
      'customer message and writes the reply itself; the colleague answers from its own instructions and knowledge.',
      '"Actions you can take": only with a capability besides handoff; lists the stages, the open case and the follow-ups with their ids. ' \
      'With open_case, the two lines above about missing information change: what is not there, or must be confirmed with the ' \
      'team, goes to the team in a support case (open_case, or add_to_case when one is open) and the AI keeps the conversation; ' \
      'the handoff is only for a customer who asks for a person or a matter a person must take over.',
      '"Company memory": short facts and the way of speaking that every agent of the account gets in every answer, whatever its ' \
      'knowledge_scope. Administrators write them in the app; do not repeat them in the instructions.',
      '"Company knowledge base": the articles this agent reads (knowledge_scope) that are on, up to ' \
      "#{Crm::Ai::Context::KNOWLEDGE_CHARS} characters. When they do not all fit, the " \
      'ones that share more words with the last customer messages go first, and words of the title count double. An article ' \
      "over #{Crm::Knowledge::Passages::WHOLE} characters then goes in passages: keep each question next to its answer.",
      "\"Company files\": up to #{Crm::Knowledge::Excerpts::MAX_CHARS} characters of the files this agent reads that are on and ready, the parts " \
      'that match the last customer messages when they do not all fit.',
      '"What the company knows about this customer": short notes that the team saved, and the ones the AI keeps itself (marked AI) from ' \
      'every conversation of that customer.',
      '"Other conversations of this same customer": the last messages of the same contact in other inboxes and channels. The agent ' \
      'answers only the conversation it is in.'
    ]
  end

  def agent_tools
    TOOLS.map { |tool| { tool: tool.tool_name, description: tool.description } }
  end

  def behavior
    [
      "An answer has up to #{Crm::AiAgents::Prompt::MAX_TOKENS} tokens and goes out as chat messages: prefer short plain text.",
      "Up to #{Crm::AiAgents::Actions::MAX_CALLS} actions are applied per answer; each one leaves a private note for the team.",
      'handoff ends the turn of the agent: the customer receives handoff_message, not the answer of the model.',
      'An agent has no limit of answers in a conversation. Spam and other robots go to the team by themselves ("Spam and robots" in the ' \
      'prompt), and nothing is sent to them: do not write rules about that in the instructions.',
      'An inbox is answered by one agent or by a router, which only chooses the agent of each message by subject and never writes to the ' \
      'customer. An administrator sets routers up in Chatwoot.',
      'transfer_to_agent makes the other agent answer the same customer message, with its own instructions.',
      'provide_case_answer appears by itself when the team asked the customer something in a case.',
      'add_to_case appears with open_case while a case of the conversation is open, to write in it what the customer asks anew.'
    ]
  end
end
