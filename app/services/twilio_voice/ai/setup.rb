# Whether the AI answers a call of a "Ligação (Twilio)" inbox, and what it says when it does.
#
#   setup = TwilioVoice::Ai::Setup.new(channel: channel, conversation: conversation)
#   setup.problem   # nil when the AI can answer now, else a code (see #problem)
#   (TwilioVoice::Ai::Session reads it during the call: #instructions and #language touch the database, so the
#   bridge calls them before the call starts; the rest is memoized.)
#   setup.instructions / setup.tools / setup.api_key / setup.model / setup.voice / setup.greeting
#
# The AI answers only when every one of these holds; otherwise the call rings the agents as before:
#   - "Atendimento por voz com IA" is on in the inbox (TwilioVoice::Ai::Settings);
#   - the AI of the account is on (Configurações > Inteligência artificial and the AI agents module);
#   - an AI agent answers it: the one chosen in the inbox, else the agent linked to the inbox, turned on
#     and in its hours;
#   - the account has its own OpenAI key, on the standard address (the voice runs on OpenAI Realtime);
#   - the monthly AI budget, when there is one, still fits the cost limit of one call;
#   - the conversation of the caller is not already with people (open AI handoff), like the text agent.
# The key never leaves this class except to open the provider socket (TwilioVoice::Ai::RealtimeSocket).
class TwilioVoice::Ai::Setup
  LANGUAGES = { 'pt-BR' => ['Brazilian Portuguese', 'pt'], 'en' => %w[English en], 'es' => %w[Spanish es] }.freeze
  DEFAULT_LANGUAGE = 'pt-BR'.freeze
  HANDOFF_TOOL = 'transfer_to_human'.freeze
  END_TOOL = 'end_call'.freeze
  HANDOFF_REASONS = %w[customer_asked needs_person no_information].freeze
  VOICE_RULES = 'This is a voice call: what you write is spoken. Use short sentences, one or two at a time, and ask one ' \
                'question at a time. No lists, markdown, links, emojis or abbreviations. Say numbers, prices, dates and times ' \
                'the way people say them out loud. When the call starts, greet the caller briefly and ask how you can help. ' \
                'When you do not understand what was said, ask the caller to repeat it.'.freeze

  attr_reader :channel, :conversation

  def initialize(channel:, conversation: nil)
    @channel = channel
    @conversation = conversation
  end

  def settings
    @settings ||= channel.ai_voice
  end

  def account
    channel.account
  end

  def ready?
    problem.nil?
  end

  def problem # rubocop:disable Metrics/CyclomaticComplexity, Metrics/PerceivedComplexity
    return 'disabled' unless settings.enabled?
    return 'ai_off' unless ai_on?
    return 'no_agent' if agent.nil?
    return 'out_of_hours' unless agent.hours.open?
    return 'no_key' if key.nil?
    return 'custom_endpoint' if key.api_base_url.present?

    return 'over_budget' unless Crm::Ai::Budget.new(account).allowed?(settings.max_cost_cents)

    'handed_off' if conversation&.persisted? && CrmAiHandoff.paused_for?(conversation)
  end

  def agent
    return @agent if defined?(@agent)

    chosen = settings.agent_id && CrmAiAgent.find_by(id: settings.agent_id, account_id: account.id)
    chosen ||= CrmAiAgent.active_for(channel.inbox) if settings.agent_id.nil?
    @agent = chosen&.enabled? ? chosen : nil
  end

  def api_key
    key&.api_key
  end

  def model
    settings.model
  end

  def voice
    settings.voice
  end

  def greeting
    settings.greeting.presence
  end

  def max_seconds
    settings.max_seconds
  end

  def max_cost_cents
    settings.max_cost_cents
  end

  def language
    @language ||= begin
      code = CrmAiSetting.for(account).try(:agent_language)
      LANGUAGES.key?(code) ? code : DEFAULT_LANGUAGE
    end
  end

  def language_name
    LANGUAGES.fetch(language).first
  end

  # ISO-639-1 code for the transcription of the caller's speech.
  def transcription_language
    LANGUAGES.fetch(language).last
  end

  def instructions
    [
      "You are #{agent.name}, answering a phone call for the company. Speak only #{language_name}, unless the caller speaks " \
      'another language.',
      VOICE_RULES,
      'Facts about the company (prices, policies, deadlines, stock, opening hours, how things work) come only from the ' \
      'instructions, the company memory and the knowledge base below. Never invent them, guess them or take them from your ' \
      'general knowledge.',
      "Call #{HANDOFF_TOOL} when the caller asks for a person (an attendant, a human), for a serious complaint, for a request " \
      'outside what you can do, when what they ask is not in what you were given (reason no_information), or when your ' \
      "instructions say to pass the call to a person. Never say that you are passing the call to a person unless you call #{HANDOFF_TOOL}.",
      "Call #{END_TOOL} when the caller says goodbye or has nothing else to ask. Do not say goodbye before calling it: you will " \
      'be asked to say it after.',
      now_section,
      section('Instructions', agent.instructions),
      *Crm::Ai::Context.new(conversation: context_conversation, agent: agent).sections
    ].compact.join("\n\n")
  end

  # OpenAI Realtime function tools (session.update `tools`).
  def tools
    [
      { type: 'function', name: HANDOFF_TOOL,
        description: 'Pass this call to a person of the team. The caller stays on the line while it rings for the team.',
        parameters: { type: 'object', additionalProperties: false, required: %w[reason summary],
                      properties: {
                        reason: { type: 'string', enum: HANDOFF_REASONS,
                                  description: 'customer_asked when the caller asked for a person; needs_person for a serious ' \
                                               'complaint, a request outside what you can do or a rule of your instructions; ' \
                                               'no_information when the answer is not in what you were given' },
                        summary: { type: 'string',
                                   description: 'Short summary for the person who takes the call: what the caller needs and what was said' }
                      } } },
      { type: 'function', name: END_TOOL,
        description: 'End the call when the caller says goodbye or has nothing else to ask.',
        parameters: { type: 'object', additionalProperties: false, required: %w[summary],
                      properties: { summary: { type: 'string', description: 'Short summary of the call for the team' } } } }
    ]
  end

  private

  def ai_on?
    CrmAiSetting.for(account).enabled? && AccountModules.enabled?(account, 'ai_agents')
  end

  def key
    return @key if defined?(@key)

    @key = CrmAiProviderKey.for(account, 'openai')
  end

  # Crm::Ai::Context reads the contact memory of the conversation; a call always has one.
  def context_conversation
    conversation || Conversation.new(account: account, inbox: channel.inbox)
  end

  def now_section
    zone = Crm::AiAgents::Schedule.time_zone(account)
    now = Time.current.in_time_zone(zone)
    "## Now\n#{now.strftime('%A, %Y-%m-%d %H:%M')} (#{zone.tzinfo.name})."
  end

  def section(title, text)
    return if text.blank?

    "## #{title}\n#{text}"
  end
end
