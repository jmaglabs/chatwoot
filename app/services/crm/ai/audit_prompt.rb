# What the daily audit (Crm::Ai::DailyAudit) asks the AI about one
# conversation or call, and how its answer is read. The answer is JSON:
#   { "scores": { "<criterion id>": 0-10 or true/false or null },
#     "summary": "...", "improvement": "...", "excerpt": "...",
#     "rule": { "title": "...", "content": "..." } or null }
# Texts are masked (e-mails, CPF/CNPJ and phone numbers become ***); a rule
# with personal data is dropped, because it would go into the AI's instructions.
class Crm::Ai::AuditPrompt
  # The most each text keeps, and the shorter length asked for: the answer costs
  # less and has room to end, and one a little longer is still kept whole.
  SUMMARY_CHARS = 300
  IMPROVEMENT_CHARS = 400
  EXCERPT_CHARS = 200
  ASKED_CHARS = { summary: 200, improvement: 250, excerpt: 150 }.freeze
  TITLE_CHARS = 100
  RULE_CHARS = CrmKnowledgeSuggestion::MAX_INSTRUCTION
  MASK = '***'.freeze
  # Why an answer has no score (#problem): the only one that is not a failure.
  NOT_APPLICABLE = 'not_applicable'.freeze

  def self.mask(text, limit)
    text.to_s.gsub(Crm::Ai::SelfLearning::PERSONAL_DATA, MASK).gsub(Crm::Ai::SelfLearning::PHONE, MASK)
        .squish.truncate(limit).presence
  end

  # instructions: the Instruções personalizadas of the Auditor
  # (CrmAiTeamAgent.instructions_section), or nil.
  def initialize(criteria, instructions: nil)
    @criteria = criteria
    @instructions = instructions
  end

  ANSWER_FORMAT = '{"scores":{"<id>":...},"summary":"...","improvement":"...","excerpt":"...","rule":null}'.freeze

  def system(subject)
    [*rules(subject), "Answer only JSON: #{ANSWER_FORMAT}. Write in the language of the conversation.",
     Crm::Ai::SelfLearningPrompt::DATA_RULE].join("\n\n")
  end

  # How to rate, with the Instruções personalizadas of the audit; also used by
  # the reading that learns too (Crm::Ai::CuratorAuditPrompt).
  def rules(subject)
    [
      'You audit the customer service of a company. Rate the attendant of the conversation below with the ' \
      "company's criteria, so the team can improve every day. Be fair and specific.",
      "## Criteria\n#{criteria_lines}",
      'For a 0-10 criterion give a number from 0 (bad) to 10 (excellent); for a yes/no criterion give true or false; ' \
      'give null when the criterion does not apply to this conversation.',
      "summary: one sentence about how the service went, up to #{ASKED_CHARS[:summary]} characters. improvement: one concrete " \
      "tip for the attendant, up to #{ASKED_CHARS[:improvement]} characters, or \"\" when nothing needs to change. excerpt: a " \
      "short quote of the attendant (up to #{ASKED_CHARS[:excerpt]} characters) that shows the tip, or \"\".",
      rule_text(subject),
      @instructions,
      'Never write names, phone numbers, e-mails, addresses, documents or order numbers in your answer.'
    ].compact
  end

  def prompt(subject)
    kind = subject.channel == 'call' ? 'Phone call transcript' : 'Conversation'
    who = subject.handled_by == 'ai' ? 'the AI agent of the company' : 'a human attendant'
    "#{kind} of the day, handled by #{who} (oldest first):\n#{subject.lines.join("\n")}"
  end

  # { scores: { 'id' => points }, summary:, improvement:, excerpt:, rule: } or nil.
  def parse(content)
    data = json(content)
    scores = points(data && data['scores'])
    return if scores.empty?

    { scores: scores, summary: self.class.mask(data['summary'], SUMMARY_CHARS),
      improvement: self.class.mask(data['improvement'], IMPROVEMENT_CHARS),
      excerpt: self.class.mask(data['excerpt'], EXCERPT_CHARS), rule: rule(data['rule']) }
  end

  # Why an answer that #parse refused has no score, as a code without any text of it:
  # every criterion null (NOT_APPLICABLE), no JSON, no scores or scores of other criteria.
  def problem(content)
    data = json(content)
    return 'not_json' if data.nil?

    scores = data['scores']
    return 'no_scores' if !scores.is_a?(Hash) || scores.empty?

    scores.values.all?(&:nil?) ? NOT_APPLICABLE : 'other_scores'
  end

  # Weighted average 0-10 of the criteria that apply.
  def weighted(scores)
    applied = @criteria.select { |criterion| scores.key?(criterion.id.to_s) }
    total = applied.sum(&:weight)
    return if total.zero?

    (applied.sum { |criterion| scores[criterion.id.to_s] * criterion.weight } / total).round(1)
  end

  private

  def json(content)
    text = content.to_s[/\{.*\}/m]
    data = text ? JSON.parse(text) : nil
    data if data.is_a?(Hash)
  rescue JSON::ParserError
    nil
  end

  def criteria_lines
    @criteria.map do |criterion|
      scale = criterion.scale == 'yes_no' ? 'yes/no' : '0-10'
      text = "- id #{criterion.id}: #{criterion.name} (#{scale}, weight #{criterion.weight})"
      criterion.description.present? ? "#{text}. #{criterion.description}" : text
    end.join("\n")
  end

  def rule_text(subject)
    return 'rule: always null.' unless subject.handled_by == 'ai'

    'rule: when the AI agent made a mistake that a general rule in its instructions would avoid next time, ' \
      "{\"title\": the short reason, up to #{TITLE_CHARS} characters, \"content\": the rule written as an instruction " \
      "to the agent, up to #{RULE_CHARS} characters}. The rule must work for every customer: nothing about this " \
      'customer or this case. Otherwise null.'
  end

  def points(raw)
    return {} unless raw.is_a?(Hash)

    @criteria.each_with_object({}) do |criterion, found|
      value = criterion.points_for(raw[criterion.id.to_s])
      found[criterion.id.to_s] = value unless value.nil?
    end
  end

  def rule(raw)
    return unless raw.is_a?(Hash)

    title = raw['title'].to_s.squish.truncate(TITLE_CHARS, omission: '')
    content = raw['content'].to_s.strip.truncate(RULE_CHARS, omission: '')
    return if title.blank? || content.blank?
    return if [title, content].any? { |text| Crm::Ai::SelfLearning::PERSONAL_DATA.match?(text) || Crm::Ai::SelfLearning::PHONE.match?(text) }

    { title: title, content: content }
  end
end
