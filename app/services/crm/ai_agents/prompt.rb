# What the model receives for one answer of an AI agent: the system prompt and
# the tools. The same for a real conversation (Crm::AiAgents::Responder) and
# for a test (Crm::AiAgents::TestRun).
#
# targets: agents this one may pass the conversation to now.
# context: Crm::Ai::Context with the company memory, what this agent may read of the knowledge base and the contact notes.
class Crm::AiAgents::Prompt
  MAX_TOKENS = 800
  TEMPERATURE = 0.3

  def initialize(agent:, actions:, context:, targets: [])
    @agent = agent
    @actions = actions
    @context = context
    @targets = targets
  end

  def request(history)
    { messages: history, system: system(history), tools: tools, temperature: TEMPERATURE, max_tokens: MAX_TOKENS }
  end

  def self.recent_customer_text(history)
    history.select { |item| item[:role] == 'user' }.last(5).map { |item| item[:said] || item[:content] }.join("\n")
  end

  private

  def tools
    list = @agent.capability?('handoff') ? [Crm::AiAgents::HandoffTool] : []
    list << Crm::AiAgents::TransferTool if @targets.any?
    list + @actions.tools
  end

  def system(history)
    [
      "You are #{@agent.name}, a customer service assistant. Answer in the customer's language, briefly and politely.",
      'Facts about the company (prices, policies, deadlines, stock, opening hours, how things work) come only from the instructions, ' \
      'the company memory, the knowledge base and the files below. Never invent them, guess them or take them from your general knowledge.',
      'When what the customer asks is not there, do not answer it: call the handoff tool with the reason no_information. ' \
      'The customer is told that you do not have the information and a person takes over.',
      'Also call the handoff tool when the customer asks for a person or when you cannot help.',
      routes_section,
      @actions.prompt_section,
      media_section(history),
      section('Instructions', @agent.instructions),
      *@context.sections
    ].compact.join("\n\n")
  end

  def routes_section
    return if @targets.empty?

    lines = @targets.map do |target|
      "- id #{target.id}: #{target.name}#{": #{target.routing_description}" if target.routing_description.present?}"
    end
    "## Agents you can pass to\nWhen the customer need matches one of these agents better than you, " \
      "call transfer_to_agent with its id instead of answering.\n#{lines.join("\n")}"
  end

  def media_section(history)
    return unless @agent.reads_media? || history.any? { |item| item[:media] }

    Crm::AiAgents::MediaText.rules(@agent)
  end

  def section(title, text)
    return if text.blank?

    "## #{title}\n#{text}"
  end
end
