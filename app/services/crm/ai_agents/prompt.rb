# What the model receives for one answer of an AI agent: the system prompt and
# the tools. The same for a real conversation (Crm::AiAgents::Responder) and
# for a test (Crm::AiAgents::TestRun).
#
# targets: agents this one may pass the conversation to now.
# came_from: name of the agent that had the conversation, only in the first answer after it changed.
# context: Crm::Ai::Context with the company memory, what this agent may read of the knowledge base and the contact notes.
# toolbox: Crm::AiTools::Toolbox with the tools of other systems the agent may call.
# guidance: what the team told the AI to know or do in this conversation (Crm::AiAgents::Guidance), oldest first.
# reviewed: what the team already checked about spam and robots here (Crm::AiAgents::UnwantedContact.reviewed), or nil.
# human_away: the section that says nobody of the team is available now (Crm::AiAgents::HumanAway), or nil.
# consultant: Crm::AiAgents::ConsultTool with the colleagues this agent may ask now, or nil.
class Crm::AiAgents::Prompt
  MAX_TOKENS = 800
  TEMPERATURE = 0.3
  # Without the tool call nobody is told: the customer waits for a person that never comes (see Crm::AiAgents::PromiseCheck).
  PROMISE_RULE = 'Never tell the customer that you are passing them to a person or to the team, or that they should wait a ' \
                 'moment while you check something, unless in this same answer you call the tool that does it (handoff, or ' \
                 'open_case / add_to_case when you have them). Nobody reads the conversation otherwise. Without the tool, ' \
                 'answer with what you know.'.freeze

  def initialize(agent:, actions:, context:, targets: [], came_from: nil, toolbox: nil, guidance: [], human_away: nil, reviewed: nil, # rubocop:disable Metrics/ParameterLists
                 consultant: nil)
    @agent = agent
    @human_away = human_away
    @reviewed = reviewed
    @guidance = Array(guidance).compact_blank
    @actions = actions
    @toolbox = toolbox
    @context = context
    @targets = targets
    @came_from = came_from
    @consultant = consultant
  end

  def request(history)
    { messages: history, system: system(history), tools: tools, temperature: TEMPERATURE, max_tokens: MAX_TOKENS }
  end

  def self.recent_customer_text(history)
    history.select { |item| item[:role] == 'user' }.last(5).map { |item| item[:said] || item[:content] }.join("\n")
  end

  # Language and tone of Configurações da IA; the instructions of the agent win.
  def self.style_rule(account)
    setting = CrmAiSetting.for(account)
    language = LANGUAGES[setting.try(:agent_language)]
    tone = TONES[setting.try(:agent_tone)] || 'polite'
    answer = language ? "Answer in #{language}, unless the customer writes in another language" : "Answer in the customer's language"
    rule = "#{answer}, briefly, with a #{tone} tone."
    return rule if language.nil? && tone == 'polite'

    "#{rule} When your instructions below ask for another language or tone, follow the instructions."
  end

  private

  def tools
    list = @agent.capability?('handoff') ? [Crm::AiAgents::HandoffTool] : []
    list << Crm::AiAgents::TransferTool if @targets.any?
    list << @consultant if @consultant
    list + @actions.tools + (@toolbox&.tools || [])
  end

  def system(history)
    [
      "You are #{@agent.name}, a customer service assistant. #{style_rule}",
      'Facts about the company (prices, policies, deadlines, stock, opening hours, how things work) come only from the instructions, ' \
      'the company memory, the knowledge base, the files and the guidance from your team below. Never invent them, guess them or take ' \
      'them from your general knowledge.',
      *missing_information_rules,
      PROMISE_RULE,
      unwanted_section,
      now_section,
      @human_away,
      came_from_section,
      routes_section, @consultant&.prompt_section,
      @actions.prompt_section,
      @toolbox&.prompt_section,
      media_section(history),
      section('Instructions', @agent.instructions),
      guidance_section,
      *@context.sections
    ].compact.join("\n\n")
  end

  LANGUAGES = { 'pt-BR' => 'Brazilian Portuguese', 'en' => 'English', 'es' => 'Spanish' }.freeze
  TONES = { 'friendly' => 'friendly and warm', 'formal' => 'formal and polite', 'casual' => 'casual and relaxed' }.freeze

  def style_rule
    self.class.style_rule(@agent.account)
  end

  # With cases, what the AI does not know goes to the team in a case and the AI
  # keeps the conversation (Crm::AiAgents::Actions#open_case_section).
  def missing_information_rules
    person = 'Call the handoff tool only when the customer asks for a person (an attendant, a human), for a serious complaint, ' \
             'for a request outside what you can do, when your instructions say to pass the conversation to a person, or in the ' \
             'cases of "Spam and robots" below.'
    if @actions.case_tool?
      return ['When what the customer asks is not there, or you are not sure of it, do not answer it and do not guess: send it ' \
              'to the team in a support case (open_case, or add_to_case when a case is open) and tell the customer, in one ' \
              'short and natural sentence, that you will confirm this information and get back soon (for example "Vou ' \
              'confirmar essa informação e já te retorno."). Do not mention a person, an attendant, the team or a specialist, ' \
              'and do not use the handoff tool for that.', person]
    end

    ['When what the customer asks is not there, or you are not sure of it, do not answer it: call the handoff tool with the ' \
     'reason no_information. The customer is told that you will confirm the information and get back.', person]
  end

  def unwanted_section
    [Crm::AiAgents::UnwantedContact::RULES, @reviewed].compact.join("\n") if @agent.capability?('handoff')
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

  # The team speaks here, not the customer: it is followed like the instructions, and its data is passed on as given.
  def guidance_section
    return if @guidance.empty?

    lines = @guidance.map { |text| "- #{text.strip.gsub(/\s*\n\s*/, ' ')}" }
    "## Guidance from your team for this conversation\nA person of your team wrote this for you; the customer does not see it. " \
      "Follow it, newest last. #{Crm::AiAgents::GuidanceWriting::FACTS_RULE} #{Crm::AiAgents::GuidanceWriting::ORDERS_RULE} " \
      "Write your answers in your own words.\n#{lines.join("\n")}"
  end

  def section(title, text)
    return if text.blank?

    "## #{title}\n#{text}"
  end
end
