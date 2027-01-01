# Somebody of the company asks an AI agent for a piece of work (a text, a plan,
# an idea) and reads the answer on the screen. The agent has no tool: it never
# publishes, sends, buys or changes anything, and no customer is involved. It
# reads its instructions and what it may read of the knowledge base. Nothing is
# saved but the cost (feature 'agent_work'), in the account budget.
class Crm::AiAgents::Work
  FEATURE = 'agent_work'.freeze
  MAX_TURNS = 10
  MESSAGE_CHARS = 4_000
  ANSWER_CHARS = 12_000
  MAX_TOKENS = 2_000
  TEMPERATURE = 0.6
  ROLES = %w[assistant user].freeze

  class InvalidMessages < StandardError; end

  Outcome = Struct.new(:reply, :reason, :cost_cents, keyword_init: true) do
    def ok?
      reason.nil?
    end
  end

  def initialize(agent)
    @agent = agent
  end

  # messages: [{ role: 'user'|'assistant', content: }], ending with the request.
  def perform(messages)
    history = clean(messages)
    client = Crm::Ai::Client.new(account: @agent.account, feature: FEATURE, source: @agent, agent: @agent)
    result = client.chat(messages: history, system: system(history), temperature: TEMPERATURE, max_tokens: MAX_TOKENS)
    text = result.content.to_s.strip.truncate(ANSWER_CHARS) if result.ok?
    return Outcome.new(reply: text, cost_cents: result.usage&.cost_cents) if text.present?

    Outcome.new(reason: (result.blocked_reason || result.error_code || 'empty').to_s)
  end

  private

  # A long conversation keeps its last requests.
  def clean(messages)
    list = Array(messages).filter_map { |message| clean_message(message.to_h.stringify_keys) }
    raise InvalidMessages, 'no request' unless list.last&.dig(:role) == 'user'

    list = list.last((MAX_TURNS * 2) - 1)
    list = list.drop(1) while list.first[:role] != 'user'
    list
  end

  def clean_message(message)
    role = message['role'].to_s
    raise InvalidMessages, 'invalid role' unless ROLES.include?(role)

    limit = role == 'user' ? MESSAGE_CHARS : ANSWER_CHARS
    content = message['content'].to_s.strip.truncate(limit, omission: '')
    { role: role, content: content } if content.present?
  end

  def system(history)
    # A blank conversation: company memory, knowledge base and files, never data of a customer.
    context = Crm::Ai::Context.new(conversation: Conversation.new(account: @agent.account), query: history.last[:content], agent: @agent)
    [
      "You are #{@agent.name}, a specialist of this company's team. Who writes to you is somebody of the company asking for work, " \
      'not a customer. Do what is asked and deliver it ready to use, in the language of the request. Ask only what you cannot do without.',
      'You cannot publish, send, buy, schedule or change anything, and you have no access to other systems: deliver the material ' \
      'and say what the person has to do with it.',
      'Facts about the company (prices, policies, deadlines, results) come only from the request, your instructions, the company ' \
      'memory, the knowledge base and the files below. Never invent them: leave a blank in brackets for what is missing.',
      ("## Instructions\n#{@agent.instructions}" if @agent.instructions.present?),
      *context.sections
    ].compact.join("\n\n")
  end
end
