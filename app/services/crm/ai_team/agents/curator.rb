# Curador de conhecimento: owns "Aprender com as conversas". Once a day (when
# on "Uma vez por dia") it reads the conversations a person resolved
# (Crm::Ai::SelfLearning); in the Central de IA an administrator asks it to read
# now ("analise as conversas recentes", "aprenda com as conversas desta semana
# da caixa Vendas"). It only suggests: what it learns waits for an
# administrator in Cérebro.
#
# A request reads the conversations with a reply of a person in the period
# (the last 7 days when the question has none; never the whole history) and,
# when the question names one, of one inbox: all of them or, with a limit of
# conversations on the card (Crm::Ai::DailyLimit), the newest up to it. Up to the amount the account
# chose (Equipe de IA > Curador) it starts at once; above it, or above what is
# left of the monthly limit of the AI, it proposes and waits for a confirmation
# (Crm::AiTeam::Curator::Approval). It stops by itself when it costs 30% more
# than the estimate. A question about how it is going shows the
# suggestions waiting and the last reading.
class Crm::AiTeam::Agents::Curator
  include Crm::AiTeam::Curator::Text

  KIND = 'curator'.freeze
  # Accented letters are not word characters for \b: the words are bounded by letters instead.
  # The whole history or a year: not read at once, the card has a period of the person's choice.
  ALL = /(?<![[:alpha:]])(tud[oa]|tod[oa]s?\s+(as\s+conversas|o\s+hist[oó]rico)|desde\s+o\s+in[ií]cio|
         hist[oó]rico\s+(todo|inteiro|completo)|all\s+(the\s+)?(conversations|history)|whole\s+history|everything)(?![[:alpha:]])/ix
  YEAR = /(?<![[:alpha:]])(365\s+dias|(um|1|[uú]ltimo)\s+ano|12\s+meses|last\s+year|365\s+days)(?![[:alpha:]])/i
  STATUS = /(?<![[:alpha:]])(status|andamento|como\s+(est[aá]|anda|foi)|quantas\s+sugest[[:alpha:]]*|pendentes?|
            [uú]ltima\s+(leitura|an[aá]lise)|how\s+is\s+it\s+going|pending)(?![[:alpha:]])/ix
  REQUEST = /(?<![[:alpha:]])(an[aá]lis[[:alpha:]]*|aprend[[:alpha:]]*|ler|leia|l[eê]|estud[[:alpha:]]*|read|learn|
             analy[sz][[:alpha:]]*)(?![[:alpha:]])/ix
  INBOX_WORD = /\b(caixa|inbox|canal)\b/i
  INBOX_ID = /\b(?:caixa|inbox|canal)\s*(?:de\s+entrada\s*)?(?:n[ºo°]?\s*|#\s*)?(\d{1,9})\b/i
  INBOX_AFTER = /\b(?:caixa|inbox|canal)\s+(?:de\s+entrada\s+)?(?:d[aeo]s?\s+)?(.+)/i
  MAX_INBOXES_LISTED = 15

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, **)
    return status_reply if STATUS.match?(question) && !REQUEST.match?(question)

    inbox = inbox_in(question)
    return inbox_not_found_reply if inbox == :not_found

    return reply(t('whole_history')) if whole_history?(question)

    request_reply(Request.new(question, inbox, period_in(question)))
  end

  # What one question asks: the period and the inbox.
  Request = Struct.new(:question, :inbox, :period) do
    def range = period.first
    def label = period.last
  end

  private

  def request_reply(request)
    targets = Crm::Ai::SelfLearningTargets.new(@account, range: request.range, inbox_id: request.inbox&.id,
                                                         limit: CrmAiSetting.for(@account).learning_daily_limit)
    where = where_text(request)
    return reply(t('nothing_new', where: where), actions: [link_to_suggestions]) if targets.count.zero?

    problem = problem_reply
    return problem if problem

    estimate = Crm::Ai::SelfLearningEstimate.new(@account, sample: targets.sample).payload(targets.size)
    return proposal_reply(request, targets, estimate, where) if estimate[:needs_confirmation]

    start_reply(targets, estimate, where)
  end

  # Why a reading cannot start now (nil: it can).
  def problem_reply
    running = Crm::Ai::SelfLearningRequest.running(@account).order(:id).last
    return reply(running_text(running)) if running

    blocked = Crm::AiTeam.blocked_reason(@account)
    reply(t(blocked.to_s == 'over_budget' ? 'blocked.budget' : 'blocked.off'), status: 'blocked', error_code: blocked.to_s) if blocked
  end

  def start_reply(targets, estimate, where)
    run = Crm::Ai::SelfLearningRequest.start!(@account, targets, user: @user)
    lines = [t('started', count: targets.size, where: where, amount: money(estimate[:total_cents])),
             limited_text(targets), t('cap', cap: money(estimate[:cap_cents])), t('only_suggests')]
    reply(lines.compact.join("\n\n"), actions: [learning_run_action(run), link_to_suggestions],
                                      payload: { run_id: run.id, count: targets.size, total_cents: estimate[:total_cents] })
  rescue Crm::Ai::SelfLearningRequest::Busy
    problem_reply
  end

  def proposal_reply(request, targets, estimate, where)
    count = targets.size
    label = t('actions.read', count: count, amount: money(estimate[:total_cents]))
    reply(proposal_text(targets, estimate, where).join("\n\n"),
          actions: [decision('approve', label, 'started'), decision('reject', t('actions.not_now'), 'not_started')],
          activity_kind: 'proposal', activity_status: 'proposed',
          payload: proposal_payload(request, count, estimate).merge(approve_label: label))
  end

  def proposal_text(targets, estimate, where)
    count = targets.size
    lines = [t('proposal.found', count: count, where: where), limited_text(targets),
             t('proposal.cost', amount: money(estimate[:total_cents]), each: money(estimate[:per_conversation_cents]))]
    lines << t('proposal.over_budget', remaining: money(estimate[:remaining_cents])) if estimate[:over_budget]
    lines << t('proposal.above_limit', limit: money(estimate[:confirm_cents])) unless estimate[:over_budget]
    lines.compact + [t('cap', cap: money(estimate[:cap_cents])), t('only_suggests'), t('proposal.confirm')]
  end

  # The limit of the card leaves older conversations of the period out (nil: it does not).
  def limited_text(targets)
    t('limited', count: targets.size, available: targets.count) if targets.size < targets.count
  end

  def proposal_payload(request, count, estimate)
    range = request.range
    { action: 'read', since: range&.begin&.iso8601, until: range&.end&.iso8601, exclude_end: range&.exclude_end?,
      inbox_id: request.inbox&.id, period_label: request.label, count: count, total_cents: estimate[:total_cents] }
  end

  def status_reply
    pending = CrmKnowledgeSuggestion.where(account_id: @account.id).pending.count
    settings = CrmAiSetting.for(@account)
    lines = [t('status.pending', count: pending)]
    lines << daily_text(settings)
    lines << last_run_text
    lines << t('status.how_to_ask')
    reply(lines.compact.join("\n\n"), actions: [link_to_suggestions])
  end

  def daily_text(settings)
    return t('status.on_demand') if settings.learning_on_demand?
    return t('status.resolve') if settings.learning_on_resolve?

    limit = settings.learning_daily_limit
    limit ? t('status.daily', count: limit) : t('status.daily_all')
  end

  def last_run_text
    run = Crm::Ai::SelfLearningRequest.latest(@account)
    return if run.nil?
    return running_text(run) if run.display_status == 'running'

    t('status.last_run', read: t('counts.read', count: run.items_processed), created: t('counts.created', count: run.items_created),
                         when: Crm::AiTeam.waited(run.finished_at || run.started_at))
  end

  # The daily reading has no total to show.
  def running_text(run)
    requested = run.details.to_h['requested'].to_i
    requested.positive? ? t('running', read: run.items_processed, requested: requested) : t('running_daily')
  end

  # "todas as conversas" with a period ("dos últimos 30 dias") is a request of that period.
  def whole_history?(question)
    YEAR.match?(question) || (ALL.match?(question) && period_key(question).nil?)
  end

  def period_key(question)
    Crm::AiTeam::Period::PATTERNS.find { |_key, pattern| pattern.match?(question.to_s) }&.first
  end

  def period_in(question)
    key = period_key(question) || 'last_7_days'
    period = Crm::AiTeam::Period.new(key, @account)
    [period.range, period.label]
  end

  # The inbox the question names ("caixa 15", "caixa Vendas", or just its name); nil
  # when it names none, :not_found when it says "caixa" with a name of no inbox.
  def inbox_in(question)
    inboxes = @account.inboxes.to_a
    id = question.to_s[INBOX_ID, 1]
    found = id ? inboxes.find { |inbox| inbox.id == id.to_i } : full_named(question, inboxes) || part_named(question, inboxes)
    found || (id || INBOX_WORD.match?(question) ? :not_found : nil)
  end

  # The inbox whose whole name is in the question (the longest name wins).
  def full_named(question, inboxes)
    inboxes.select { |inbox| named?(question, inbox.name) }.max_by { |inbox| inbox.name.length }
  end

  # "caixa Vendas" for the inbox "UUCAB - Vendas": the longest run of words after
  # "caixa" that is part of the name of exactly one inbox.
  def part_named(question, inboxes)
    words = plain(question.to_s[INBOX_AFTER, 1]).split.first(4)
    words.size.downto(1) do |size|
      part = " #{words.first(size).join(' ')} "
      next if part.strip.length < 3

      matches = inboxes.select { |inbox| " #{plain(inbox.name)} ".include?(part) }
      return matches.first if matches.one?
    end
    nil
  end

  def named?(question, name)
    name = plain(name)
    name.length >= 3 && " #{plain(question)} ".include?(" #{name} ")
  end

  def plain(text)
    I18n.transliterate(text.to_s).downcase.gsub(/[^a-z0-9]+/, ' ').squish
  end

  def inbox_not_found_reply
    names = @account.inboxes.order(:name).limit(MAX_INBOXES_LISTED).pluck(:id, :name)
    reply(([t('inbox_not_found')] + names.map { |id, name| "- #{name} (#{id})" }).join("\n"))
  end

  def where_text(request)
    request.inbox ? t('where_inbox', period: request.label, inbox: request.inbox.name) : t('where', period: request.label)
  end

  def learning_run_action(run)
    { type: 'learning_run', run_id: run.id, state: 'running', label: t('actions.running') }
  end

  def decision(type, label, done)
    { type: type, label: label, done_label: t("decision.#{done}") }
  end

  def reply(content, actions: [], **)
    Crm::AiTeam::Reply.new(content: content, actions: actions, **)
  end
end
