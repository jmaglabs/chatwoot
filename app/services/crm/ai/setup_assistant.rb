# The assistant of the "Configuração inicial": a short interview of the
# administrator about the company, then a proposal for the first setup (facts
# for the company memory, knowledge base articles and the first AI agent).
# It only talks to the administrator and only proposes: nothing is saved here
# (see Crm::Ai::SetupApply), no agent is turned on and no customer is reached.
#
#   assistant = Crm::Ai::SetupAssistant.new(account, provider: 'gemini')
#   outcome = assistant.reply(messages)    # => data { reply:, ready: } or reason
#   outcome = assistant.propose(messages)  # => data { facts:, articles:, agent: } or reason
#
# messages: the interview so far, [{ role: 'assistant'|'user', content: }],
# ending with the administrator's answer. The first question is a fixed text of
# the screen, so nothing is spent until the administrator answers.
#
# Uses the account's own key of a provider it has, with the cheapest model of
# that provider (Crm::Ai::AccountProvider.default_model_for). The calls go
# through Crm::Ai::Client (feature 'setup_assistant'): the AI switch and the
# monthly budget apply, and they show in "Uso da IA".
class Crm::Ai::SetupAssistant
  FEATURE = 'setup_assistant'.freeze
  # Cheapest first.
  PREFERENCE = %w[gemini anthropic openai openrouter].freeze
  ROLES = %w[assistant user].freeze
  MAX_TURNS = 12
  MESSAGE_CHARS = 2_000
  REPLY_TOKENS = 600
  PROPOSAL_TOKENS = 4_000
  # What it is asked to write in each article: the answer has to fit PROPOSAL_TOKENS.
  ARTICLE_CHARS = 4_000
  TEMPERATURE = 0.3
  MAX_FACTS = 10
  MAX_ARTICLES = 5
  # Room for the administrator to add more by hand.
  INSTRUCTIONS_CHARS = 3_000

  class InvalidMessages < StandardError; end

  Outcome = Struct.new(:data, :reason, keyword_init: true) do
    def ok?
      reason.nil?
    end
  end

  # Providers the account has a key of, cheapest first.
  def self.providers(account)
    ready = Crm::Ai::AccountProvider.ready_providers(account)
    PREFERENCE.select { |slug| ready.include?(slug) }
  end

  attr_reader :provider_slug

  def initialize(account, provider: nil)
    @account = account
    choices = self.class.providers(account)
    @provider_slug = choices.include?(provider.to_s) ? provider.to_s : choices.first
  end

  def model
    @provider_slug && Crm::Ai::AccountProvider.default_model_for(@provider_slug)
  end

  def reply(messages)
    result = call(clean_messages(messages), system: interview_prompt, max_tokens: REPLY_TOKENS)
    return failure(result) unless result.ok?

    Outcome.new(data: parse_reply(result.content))
  end

  def propose(messages)
    messages = clean_messages(messages, answered: false)
    result = call([{ role: 'user', content: transcript(messages) }], system: proposal_prompt, max_tokens: PROPOSAL_TOKENS)
    return failure(result) unless result.ok?

    proposal = parse_proposal(result.content)
    proposal ? Outcome.new(data: proposal) : Outcome.new(reason: 'invalid_answer')
  end

  private

  def call(messages, system:, max_tokens:)
    provider = Crm::Ai::AccountProvider.new(@account, provider: @provider_slug, model: model)
    Crm::Ai::Client.new(account: @account, feature: FEATURE, source: @account, provider: provider)
                   .chat(messages: messages, system: system, temperature: TEMPERATURE, max_tokens: max_tokens)
  end

  def failure(result)
    Outcome.new(reason: (result.blocked_reason || result.error_code).to_s)
  end

  # The interview as the screen sent it: known roles, text cut to size, not
  # too long, with an answer of the administrator (for the next question, as
  # the last message).
  def clean_messages(messages, answered: true)
    list = Array(messages).filter_map { |message| clean_message(message.to_h.stringify_keys) }
    raise InvalidMessages, 'no answer' if (answered ? list.last(1) : list).none? { |message| user?(message) }
    raise InvalidMessages, 'too long' if list.count { |message| user?(message) } > MAX_TURNS

    list
  end

  def user?(message)
    message[:role] == 'user'
  end

  def clean_message(message)
    role = message['role'].to_s
    raise InvalidMessages, 'invalid role' unless ROLES.include?(role)

    content = message['content'].to_s.strip.truncate(MESSAGE_CHARS, omission: '')
    { role: role, content: content } if content.present?
  end

  def transcript(messages)
    lines = messages.map { |message| "#{message[:role] == 'user' ? 'Administrator' : 'Assistant'}: #{message[:content]}" }
    "Interview (oldest first):\n#{lines.join("\n")}"
  end

  def interview_prompt
    [
      'You help the administrator of a company set up its first customer service AI agent in Chatwoot, a ' \
      'customer service platform. Interview the administrator to learn about the company.',
      'Ask one short question at a time, friendly and simple, in the language of the administrator. Cover, in this ' \
      'order and skipping what was already said: what the company does and sells; main products or services with ' \
      'prices; opening hours; address or area served; the questions customers ask most, with the answers; the way ' \
      'of speaking with customers; what the agent must never do or promise; when to pass the conversation to a person.',
      'When the administrator does not know or wants to skip a topic, move on. Never ask for passwords, API keys, ' \
      'card numbers or data of customers.',
      "After at most #{MAX_TURNS} answers, or once the main topics are covered, or when the administrator asks to " \
      'finish, say in one sentence that the proposal can be built now and set ready to true.',
      'Answer only JSON: {"reply":"...","ready":false}.',
      Crm::Ai::CompanyFacts.new(@account).section
    ].compact.join("\n\n")
  end

  def proposal_prompt
    [
      'From the interview below, write the first setup of the company in Chatwoot. Use only what the administrator ' \
      'said: never invent prices, hours, addresses, phone numbers or policies. Leave out what is missing.',
      "facts: up to #{MAX_FACTS} short facts that always hold and every answer may need (opening hours, address, " \
      "way of speaking), each up to #{CrmCompanyMemory::MAX_CONTENT} characters. Skip facts already in the company memory below.",
      "articles: up to #{MAX_ARTICLES} knowledge base articles for longer material (products and prices, policies, " \
      "common questions with answers). Title up to #{CrmKnowledgeItem::MAX_TITLE} characters, content up to " \
      "#{ARTICLE_CHARS} characters.",
      'agent: the first AI agent. name up to 80 characters. instructions: written to the agent (you ...), its role, ' \
      'way of speaking, what to do, what never to do and when to pass the conversation to a person, up to ' \
      "#{INSTRUCTIONS_CHARS} characters; do not repeat the facts and articles, it reads them. handoff_message: what " \
      "it tells the customer when it passes the conversation to a person, up to #{CrmAiAgent::MAX_HANDOFF_MESSAGE} characters.",
      'Write in the language of the interview. Answer only JSON: {"facts":["..."],"articles":[{"title":"...",' \
      '"content":"..."}],"agent":{"name":"...","instructions":"...","handoff_message":"..."}}',
      Crm::Ai::CompanyFacts.new(@account).section
    ].compact.join("\n\n")
  end

  def json_of(content)
    json = content.to_s[/\{.*\}/m]
    data = json ? JSON.parse(json) : nil
    data.is_a?(Hash) ? data : nil
  rescue JSON::ParserError
    nil
  end

  # A model that answers in plain text still gives a usable question.
  def parse_reply(content)
    data = json_of(content)
    text = data ? data['reply'].to_s.strip : content.to_s.strip
    { reply: text.truncate(MESSAGE_CHARS, omission: ''), ready: data ? ActiveModel::Type::Boolean.new.cast(data['ready']) == true : false }
  end

  def parse_proposal(content)
    data = json_of(content)
    return if data.nil?

    agent = data['agent'].is_a?(Hash) ? data['agent'] : {}
    proposal = { facts: clean_facts(data['facts']), articles: clean_articles(data['articles']), agent: clean_agent(agent) }
    proposal unless proposal[:facts].empty? && proposal[:articles].empty? && proposal[:agent][:instructions].empty?
  end

  def clean_facts(facts)
    Array(facts).map { |fact| fact.to_s.squish.truncate(CrmCompanyMemory::MAX_CONTENT, omission: '') }
                .compact_blank.uniq.first(MAX_FACTS)
  end

  def clean_articles(articles)
    Array(articles).filter_map do |article|
      next unless article.is_a?(Hash)

      title = article['title'].to_s.squish.truncate(CrmKnowledgeItem::MAX_TITLE, omission: '')
      text = article['content'].to_s.strip.truncate(CrmKnowledgeItem::MAX_CONTENT, omission: '')
      { title: title, content: text } if title.present? && text.present?
    end.first(MAX_ARTICLES)
  end

  def clean_agent(agent)
    {
      name: agent['name'].to_s.squish.truncate(80, omission: '').presence || I18n.t('crm_setup.default_agent_name'),
      instructions: agent['instructions'].to_s.strip.truncate(CrmAiAgent::MAX_INSTRUCTIONS, omission: ''),
      handoff_message: agent['handoff_message'].to_s.strip.truncate(CrmAiAgent::MAX_HANDOFF_MESSAGE, omission: '')
    }
  end
end
