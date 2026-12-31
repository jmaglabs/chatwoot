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
# (feature 'daily_audit'), so the AI switch, budget and provider checks apply;
# it rates with the main AI of the account and its reserves (Crm::AiTeam.client).
# Only conversations in the statuses the administrator chose (resolved and snoozed by
# default) are rated; one answered today and still open is rated on the day it is resolved
# (CrmAiAuditWait). Every one of them and every transcript of the day is read ("Todas as conversas do
# dia"), or up to the one limit of the Curador e Auditor (Crm::Ai::DailyLimit). A call
# with only a recording is transcribed first (Crm::Ai::DailyAuditCalls); one with nothing
# to read costs nothing: only its data is saved. A conversation where the
# customer wrote nothing since its last rating has no service to rate: it is saved as 'no_customer', without an
# AI call (the Curador may still learn from it, Crm::Ai::DailyRound). A blocked account
# (or a key its provider refuses, or many in a row without an answer, Crm::Ai::FailureStreak) stops the
# run; the next run of the same day continues where it stopped, also with the ones that failed.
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
  include Crm::Ai::DailyAuditReviews
  include Crm::Ai::DailyAuditCalls

  FEATURE = 'daily_audit'.freeze
  # The longest answer the limits of the texts allow, with a rule for an AI agent.
  MAX_TOKENS = 1_200
  TEMPERATURE = 0.1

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
    @calls = @heard = @saved = @suggested = 0
    reason = skip_reason
    return 0.tap { stop!(reason) } if reason

    subjects.wait_for_status! unless @only
    rate_all(subjects.conversations) && rate_all(subjects.calls)
    @run&.assign_attributes(items_processed: @run.items_processed + @saved, items_created: @run.items_created + @suggested)
    stop!(@stop_reason) if @stop_reason
    @saved
  end

  # Saves the rating of a reading of the Curador that also rated
  # (Crm::Ai::AuditPart): the review and, for a mistake of an AI agent, its
  # instruction suggestion. Returns the suggestions created (0 or 1).
  def keep(subject, result, run: nil, limit: Crm::Ai::CuratorAuditPrompt::MAX_TOKENS)
    @run = run
    @saved = @suggested = 0
    store(subject, result, limit) if result.ok?
    @suggested
  end

  # Rates one conversation in a call that does not learn (Crm::Ai::AuditPart#rate);
  # pending: the Crm::Ai::PendingPart the same call also answers.
  # Returns the result and the suggestions created (0 or 1).
  def rate_one(subject, run: nil, pending: nil)
    @run = run
    @saved = @suggested = 0
    result = ask(subject, nil, pending)
    store(subject, result, max_tokens(nil, pending)) unless result.stops_reading?
    [result, @suggested]
  end

  # A conversation of only the company (Crm::Ai::AuditPart): saved without a score, once.
  def keep_no_customer(subject, run: nil)
    @run = run
    @saved = 0
    save_no_customer(subject)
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
    idle_reason || Crm::AiTeam.blocked_reason(@account)&.to_s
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
    return save_call_data(subject) if subject.lines.blank? && !subject.recorded?
    return save_no_customer(subject) unless subject.customer?
    return false unless room?

    subject.recorded? ? hear(subject) : read(subject)
  end

  def read(subject)
    @calls += 1
    learning = learning_for(subject)
    result = ask(subject, learning)
    return halt(result.problem) if result.stops_reading?

    store(subject, result, max_tokens(learning))
    learn(subject, result) if learning
    streak.add(result.problem) ? halt(Crm::Ai::FailureStreak::REASON) : true
  end

  def streak
    @streak ||= Crm::Ai::FailureStreak.new(@run)
  end

  # false at the end of the batch (the next one goes on from this subject) or at the daily limit.
  def room?
    return pause if @batch && @calls + @heard >= @batch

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

  def ask(subject, learning, pending = nil)
    Crm::AiTeam.client(@account, feature: FEATURE, source: subject.record, conversation: subject.conversation)
               .chat(prompt: pending ? pending.transcript : prompt.prompt(subject), system: system(subject, learning, pending),
                     temperature: TEMPERATURE, max_tokens: max_tokens(learning, pending))
  end

  def system(subject, learning, pending)
    return prompt.system(subject) unless learning || pending

    Crm::Ai::CuratorAuditPrompt.new(learning: learning, audit: prompt, pending: pending&.analysis).text(subject)
  end

  def max_tokens(learning, pending = nil)
    (learning ? Crm::Ai::CuratorAuditPrompt::MAX_TOKENS : MAX_TOKENS) + (pending ? Crm::Ai::PendingPart::MAX_TOKENS : 0)
  end

  def learner
    @learner ||= Crm::Ai::SelfLearning.new(@account, now: @now)
  end

  # The prompt of the Curador when it still has to read this conversation (nil: rate only).
  def learning_for(subject)
    return unless subject.channel == 'conversation' && learner.wants?(subject.conversation)

    learner.learning_prompt
  end

  def learn(subject, result)
    return unless result.ok?

    @suggested += learner.absorb(subject.conversation, result.content, run: @run, asked: !@only.nil?)
  end
end
