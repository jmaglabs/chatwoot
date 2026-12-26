# Daily audit of the service of one account (Agente de IA > Auditoria da IA).
# Rates the conversations and calls of one day (see Crm::Ai::AuditSubjects)
# with the administrator's criteria and saves one CrmAiAuditReview each, with
# a score, a tip for the attendant and a short excerpt. A mistake of an AI
# agent becomes a pending instruction suggestion (Crm::Ai::AuditRule): the AI
# learns only what an administrator approves.
#
#   Crm::Ai::DailyAudit.new(account, date: Date.yesterday).perform # => reviews saved
#
# Off unless the account turned the audit on. Calls go through Crm::Ai::Client
# (feature 'daily_audit'), so the AI switch, budget and provider checks apply.
# Every conversation and transcript of the day is read ("Todas as conversas do
# dia"), or up to the one limit of the Curador e Auditor (Crm::Ai::DailyLimit). A call
# without a transcript costs nothing: only its data is saved. A blocked account
# (or a key its provider refuses) stops the run; the next run of the same day continues where it stopped.
# With batch:, at most that many are read and more? says whether the day has
# more (Crm::Ai::DailyReadingJob goes on after the last one tried, kept in the
# run, so one that could not be rated is not tried again in every batch).
#
# only: conversation ids an administrator asked to rate now (Auditoria da IA >
# Conversas, see Crm::Ai::AuditConversationsJob). It runs with the audit off
# too, rates just those conversations and is limited by their number instead
# of the daily limit. A review marked to be rated again is rated again; when
# the new rating fails, the old one stays, still marked.
#
# Curador e Auditor: with "Aprender com as conversas" on too, a conversation
# the Curador still has to read (Crm::Ai::SelfLearning#wants?) is read once for
# both parts: the same call also suggests knowledge (Crm::Ai::CuratorAuditPrompt),
# and the Curador does not read it again until it changes. The daily run then
# goes on with what is left to learn (Crm::Ai::DailyRound).
class Crm::Ai::DailyAudit
  FEATURE = 'daily_audit'.freeze
  MAX_TOKENS = 700
  TEMPERATURE = 0.1
  # What a new rating replaces in a review rated again.
  BLANK_RATING = { score: nil, scores: {}, summary: nil, improvement: nil, excerpt: nil }.freeze

  def initialize(account, date:, now: Time.current, only: nil)
    @account = account
    @date = date
    @now = now
    @only = only&.map(&:to_i)
    @more = false
  end

  # run (CrmAiBackgroundRun, optional) gets the counts shown in Uso da IA >
  # Em segundo plano: what was rated and the suggestions created (added to
  # what the run already counted, so one run may rate several days).
  def perform(run: nil, batch: nil)
    @run = run
    @batch = batch
    @calls = @saved = @suggested = 0
    reason = skip_reason
    return 0.tap { stop!(reason) } if reason

    rate_all(subjects.conversations) && rate_all(subjects.calls)
    @run&.assign_attributes(items_processed: @run.items_processed + @saved, items_created: @run.items_created + @suggested)
    stop!(@stop_reason) if @stop_reason
    @saved
  end

  # Saves the rating of a reading of the Curador that also rated
  # (Crm::Ai::AuditPart): the review and, for a mistake of an AI agent, its
  # instruction suggestion. Returns the suggestions created (0 or 1).
  def keep(subject, result, run: nil)
    @run = run
    @saved = @suggested = 0
    store(subject, result) if result.ok?
    @suggested
  end

  # Rates one conversation in a call that only rates (Crm::Ai::AuditPart#rate).
  # Returns the result and the suggestions created (0 or 1).
  def rate_one(subject, run: nil)
    @run = run
    @saved = @suggested = 0
    result = ask(subject, nil)
    store(subject, result) unless result.blocked? || result.stops_reading?(@account)
    [result, @suggested]
  end

  # Whether the run stopped before the end (nothing to rate with, a blocked
  # account or the limit): a run of several days stops too.
  def stopped?
    @stopped == true
  end

  # Nothing to rate with: the audit is off or has no criteria.
  def idle?
    idle_reason.present?
  end

  # After a batch: whether the day still has conversations or calls to rate.
  def more?
    @more
  end

  private

  # A run that already rated something is not a skipped run.
  def stop!(reason)
    @stopped = true
    @run&.stop!(reason)
  end

  def setting
    @setting ||= CrmAiAuditSetting.for(@account)
  end

  def criteria
    @criteria ||= CrmAiAuditCriterion.where(account_id: @account.id).active.ordered.to_a
  end

  def subjects
    @subjects ||= Crm::Ai::AuditSubjects.new(@account, setting, @date, only: @only).after(tried)
  end

  # The last id of each type the earlier batches of this run tried.
  def tried
    return {} unless @batch && @run

    @run.details.filter_map { |key, id| [key.delete_prefix('after_'), id] if key.start_with?('after_') }.to_h
  end

  def remember_tried(subject)
    @run.details["after_#{subject.record.class.name}"] = subject.record.id if @batch && @run
  end

  def prompt
    @prompt ||= Crm::Ai::AuditPrompt.new(criteria, instructions: CrmAiTeamAgent.instructions_section(@account, CrmAiTeamAgent::AUDITOR))
  end

  def rules
    @rules ||= Crm::Ai::AuditRule.new(@account)
  end

  def skip_reason
    idle_reason || Crm::Ai::Client.account_blocked_reason(@account)&.to_s
  end

  def idle_reason
    return 'audit_off' unless @only || (setting.persisted? && setting.enabled?)

    'no_criteria' if criteria.empty?
  end

  # false when the run stopped (daily limit or a blocked account) or the batch is done.
  def rate_all(list)
    list.each do |subject|
      return false unless rate(subject)

      remember_tried(subject)
    end
    true
  end

  def rate(subject)
    return save_call_data(subject) if subject.lines.blank?
    return false unless room?

    @calls += 1
    learning = learning_for(subject)
    result = ask(subject, learning)
    return halt(result.problem) if result.stops_reading?(@account)

    store(subject, result) unless result.blocked?
    learn(subject, result) if learning
    true
  end

  # false at the end of the batch (the next one goes on from this subject) or at the daily limit.
  def room?
    return pause if @batch && @calls >= @batch

    limit && @calls >= limit ? halt('daily_limit') : true
  end

  # Conversations are left and this run goes no further.
  def halt(reason)
    @stop_reason = reason
    false
  end

  # The batch is done: the next one goes on from this subject.
  def pause
    @more = true
    false
  end

  # How many this batch may read (what the run read before it counts); nil: every conversation of the day.
  def limit
    return @limit if defined?(@limit)

    @limit = @only ? @only.size : Crm::Ai::DailyLimit.new(@account, run: @run).left
  end

  def ask(subject, learning)
    system = learning ? Crm::Ai::CuratorAuditPrompt.new(learning: learning, audit: prompt).text(subject) : prompt.system(subject)
    Crm::Ai::Client.new(account: @account, feature: FEATURE, source: subject.record, conversation: subject.conversation,
                        agent: subject.crm_ai_agent)
                   .chat(prompt: prompt.prompt(subject), system: system, temperature: TEMPERATURE,
                         max_tokens: learning ? Crm::Ai::CuratorAuditPrompt::MAX_TOKENS : MAX_TOKENS)
  end

  def learner
    @learner ||= Crm::Ai::SelfLearning.new(@account, now: @now)
  end

  # The prompt of the Curador when it still has to read this conversation (nil: rate only).
  def learning_for(subject)
    return unless subject.channel == 'conversation' && learner.wants?(subject.conversation)

    learner.prompt_for(subject.conversation)
  end

  def learn(subject, result)
    return unless result.ok?

    @suggested += learner.absorb(subject.conversation, result.content, run: @run)
  end

  def store(subject, result)
    answer = result.ok? ? prompt.parse(result.content) : nil
    score = answer && prompt.weighted(answer[:scores])
    return save_error(subject) if score.nil?

    kept = save(subject, status: 'rated', score: score, **answer.slice(:scores, :summary, :improvement, :excerpt))
    return save_error(subject) if kept == false

    @run&.add_detail(subject.channel == 'call' ? :calls : :conversations)
    suggest_rule(subject, answer[:rule])
  end

  def save_error(subject)
    save(subject, status: 'error')
    @run&.add_detail(:errors)
  end

  def suggest_rule(subject, rule)
    return unless subject.handled_by == 'ai' && rules.suggest(subject, rule)

    @suggested += 1
    @run&.add_detail(:instruction)
  end

  # A call without a transcript: only its data, no AI call and no score.
  def save_call_data(subject)
    return true if subject.call_data.nil?

    save(subject, status: 'no_transcript')
    @run&.add_detail(:no_transcript)
    true
  end

  # A new review, or a new rating of a review marked to be rated again. A
  # failed new rating keeps the old one (and its mark). false: the review is not
  # valid, an error of this conversation only (the reading goes on with the next one).
  def save(subject, status:, **attributes)
    review = CrmAiAuditReview.find_or_initialize_by(account_id: @account.id, report_date: @date, subject: subject.record)
    return if review.persisted? && (review.reaudit_requested_at.nil? || status == 'error')

    review.update!(conversation: subject.conversation, agent_id: subject.agent_id, crm_ai_agent: subject.crm_ai_agent,
                   handled_by: subject.handled_by, channel: subject.channel, call_data: subject.call_data || {}, status: status,
                   reaudit_requested_at: nil, **BLANK_RATING, **attributes)
    @saved += 1
  rescue ActiveRecord::RecordNotUnique
    nil
  rescue ActiveRecord::RecordInvalid => e
    Rails.logger.error("[Crm::Ai::DailyAudit] account #{@account.id}, #{subject.record.class.name} #{subject.record.id}: #{e.message}")
    false
  end
end
