# What the model receives for one answer of an AI agent: the system prompt and
# the tools. The same for a real conversation (Crm::AiAgents::Responder) and
# for a test (Crm::AiAgents::TestRun).
#
# targets: agents this one may pass the conversation to now.
# came_from: name of the agent that had the conversation, only in the first answer after it changed.
# context: Crm::Ai::Context with the company memory, what this agent may read of the knowledge base and the contact notes.
# toolbox: Crm::AiTools::Toolbox with the tools of other systems the agent may call.
class Crm::AiAgents::Prompt
  MAX_TOKENS = 800
  TEMPERATURE = 0.3

  def initialize(agent:, actions:, context:, targets: [], came_from: nil, toolbox: nil) # rubocop:disable Metrics/ParameterLists
    @agent = agent
    @actions = actions
    @toolbox = toolbox
    @context = context
    @targets = targets
    @came_from = came_from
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
    list + @actions.tools + (@toolbox&.tools || [])
  end

  def system(history)
    [
      "You are #{@agent.name}, a customer service assistant. Answer in the customer's language, briefly and politely.",
      'Facts about the company (prices, policies, deadlines, stock, opening hours, how things work) come only from the instructions, ' \
      'the company memory, the knowledge base and the files below. Never invent them, guess them or take them from your general knowledge.',
      *missing_information_rules,
      now_section,
      came_from_section,
      routes_section,
      @actions.prompt_section,
      @toolbox&.prompt_section,
      media_section(history),
      section('Instructions', @agent.instructions),
      *@context.sections
    ].compact.join("\n\n")
  end

  # With cases, what the AI does not know goes to the team in a case and the AI
  # keeps the conversation (Crm::AiAgents::Actions#open_case_section).
  def missing_information_rules
    if @actions.case_tool?
      return ['When what the customer asks is not there, or you must confirm it with the team, do not answer it and do not ' \
              'guess: send it to the team in a support case (open_case, or add_to_case when a case is open) and tell the ' \
              'customer that you are checking with the team. Do not use the handoff tool for that.',
              'Call the handoff tool only when the customer asks for a person or when a person must take over the conversation.']
    end

    ['When what the customer asks is not there, do not answer it: call the handoff tool with the reason no_information. ' \
     'The customer is told that you do not have the information and a person takes over.',
     'Also call the handoff tool when the customer asks for a person or when you cannot help.']
  end

  # The date and time of the account, for "tomorrow", "this afternoon" and the reminders.
  def now_section
    zone = Crm::AiAgents::Schedule.time_zone(@agent.account)
    now = Time.current.in_time_zone(zone)
    holiday = Crm::Holidays.name(now.to_date)
    "## Now
#{now.strftime('%A, %Y-%m-%d %H:%M')} (#{zone.tzinfo.name}).#{" Today is a national holiday: #{holiday}." if holiday}"
  end

  # Without this the new agent greets again and asks what the customer already said.
  def came_from_section
    return if @came_from.blank?

    "## This conversation was with #{@came_from} until now\nYou take it from here. Go on from where it stopped: do not greet again, do not ask " \
      'what the customer already answered, and do not say that the conversation was transferred.'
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
