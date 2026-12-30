# Treinador: what to teach the team and the AI, from the conversations of the
# last DAYS days (emails are in the Webmail and are not read here):
#   - the questions customers repeat most (the same main words in at least
#     MIN_CONVERSATIONS conversations), left out the ones a quick reply
#     (Respostas rápidas) or an active article of the Base de conhecimento
#     already covers, each with a short code to suggest;
#   - how many conversations the AI passed on because it could not help, and
#     the suggestions of the daily self-learning still waiting for approval.
#
# No AI call: the questions are grouped by their words. Customer text shows
# only for questions repeated in several conversations, with numbers and
# e-mails hidden. It only suggests: the buttons open Respostas rápidas and the
# Base de conhecimento, where an administrator writes the answer.
class Crm::AiTeam::Agents::Trainer
  KIND = 'trainer'.freeze
  DAYS = 30
  MIN_CONVERSATIONS = 3
  SHOWN = 8
  # The newest customer messages read.
  SCAN = 5_000
  MIN_CHARS = 8
  MAX_CHARS = 300
  QUESTION_START = /\A(qual|quais|quanto|quantos|quantas|quando|onde|como|porque|por\sque|voces|vcs|vc|tem|teria|aceita|aceitam|
                       faz|fazem|posso|pode|podem|existe|funciona|gostaria\sde\ssaber|queria\ssaber|what|how|when|where|do\syou|can\si)\b/x
  # Words that do not tell one question from another.
  STOPWORDS = %w[
    oi ola ole bom boa dia tarde noite tudo bem por favor obrigado obrigada gostaria queria saber tem teria voces voce vcs
    qual quais quanto quantos quantas quando onde como porque que para pra com sem uma uns umas dos das nos nas pelo pela
    meu minha seu sua isso esse essa este esta aqui ainda tambem sim nao mais muito pode posso podem amigo amiga
    the and you your for are can what how when where with this that
  ].to_set.freeze

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(_question, **)
    questions = repeated_questions
    open, covered = questions.partition { |item| !covered?(item[:words]) }
    numbers = { scanned: @scanned_count, repeated: questions.size, covered: covered.size, ai_could_not_help: ai_could_not_help,
                pending_suggestions: pending_suggestions, days: DAYS }
    Crm::AiTeam::Reply.new(content: text(open.first(SHOWN), numbers).join("\n"), actions: actions(open.first(SHOWN)),
                           payload: { numbers: numbers })
  end

  private

  # [{ words:, example:, conversations: }] with the most conversations first.
  def repeated_questions
    rows = newest_questions
    @scanned_count = rows.size
    groups = Hash.new { |hash, key| hash[key] = { conversations: Set.new, texts: Hash.new(0) } }
    rows.each { |conversation_id, content| add(groups, conversation_id, content) }
    groups.filter_map { |words, group| summary(words, group) }.sort_by { |item| [-item[:conversations], item[:words]] }
  end

  # The newest customer messages: [[conversation_id, content]].
  def newest_questions
    Conversations::ChannelRule.without_email(@account.messages.incoming, @account)
                              .where(private: false, content_type: :text, created_at: DAYS.days.ago..)
                              .where.not(content: [nil, '']).reorder(id: :desc).limit(SCAN).pluck(:conversation_id, :content)
  end

  def add(groups, conversation_id, content)
    text = content.to_s.squish
    return unless text.length.between?(MIN_CHARS, MAX_CHARS) && question?(text)

    words = words_of(text)
    return if words.empty?

    groups[words][:conversations] << conversation_id
    groups[words][:texts][hide_private(text)] += 1
  end

  def summary(words, group)
    return if group[:conversations].size < MIN_CONVERSATIONS

    { words: words, conversations: group[:conversations].size, example: group[:texts].max_by { |text, count| [count, -text.length] }.first }
  end

  def question?(text)
    text.include?('?') || QUESTION_START.match?(plain(text))
  end

  def plain(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9 ]/, ' ').squish
  end

  # The main words, in order, as the key of a question.
  def words_of(text)
    plain(text).split.reject { |word| word.length < 3 || word.match?(/\d/) || STOPWORDS.include?(word) }.uniq.sort.first(6)
  end

  # Numbers (phones, documents, orders) and e-mails never show.
  def hide_private(text)
    text.gsub(/\S+@\S+/, '…').gsub(%r{\d[\d.\-/ ]{3,}\d}, '…').truncate(140)
  end

  def covered?(words)
    known_texts.any? { |known| words.all? { |word| known.include?(word) } }
  end

  def known_texts
    @known_texts ||= (CannedResponse.where(account_id: @account.id).pluck(:short_code, :content) +
                      CrmKnowledgeItem.where(account_id: @account.id, active: true).pluck(:title, :content))
                     .map { |pair| plain(pair.join(' ')).split.to_set }
  end

  def ai_could_not_help
    handoffs = CrmAiHandoff.where(account_id: @account.id, reason: 'requested_by_ai', created_at: DAYS.days.ago..)
    Reports::ChannelScope.filter(handoffs, account: @account, mode: Reports::ChannelScope::DEFAULT_MODE).count
  end

  def pending_suggestions
    CrmKnowledgeSuggestion.where(account_id: @account.id).pending.count
  end

  def text(questions, numbers)
    lines = questions.empty? ? [t('none', days: DAYS, min: MIN_CONVERSATIONS)] : [t('title', days: DAYS)] + question_lines(questions)
    lines << t('covered', count: numbers[:covered]) if numbers[:covered].positive?
    lines << t('ai_could_not_help', count: numbers[:ai_could_not_help], days: DAYS) if numbers[:ai_could_not_help].positive?
    lines << t('pending_suggestions', count: numbers[:pending_suggestions]) if numbers[:pending_suggestions].positive?
    lines + ['', t(questions.empty? ? 'next_step_none' : 'next_step')]
  end

  def question_lines(questions)
    questions.each_with_index.map do |item, index|
      t('question', number: index + 1, example: item[:example], count: item[:conversations], code: short_code(item[:words]))
    end
  end

  def short_code(words)
    words.first(3).join('-').first(30)
  end

  def actions(questions)
    [
      { type: 'link', label: t('actions.open_canned'), route: 'canned_list' },
      { type: 'link', label: t('actions.open_knowledge'), route: 'crm_ai_knowledge' },
      question_list(questions)
    ].compact
  end

  def question_list(questions)
    return if questions.empty?

    items = questions.map do |item|
      { name: item[:example], detail: "#{t('conversations', count: item[:conversations])} · /#{short_code(item[:words])}" }
    end
    { type: 'list', label: t('actions.questions'), items: items }
  end

  def t(key, **)
    I18n.t("crm_ai_team.trainer.#{key}", **)
  end
end
