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
# (feature 'daily_audit'), so the AI switch, budget and provider checks apply,
# and at most daily_limit conversations or transcripts are read a day. A call
# without a transcript costs nothing: only its data is saved. A blocked account
# stops the run; the next run of the same day continues where it stopped.
#
# only: conversation ids an administrator asked to rate now (Auditoria da IA >
# Conversas, see Crm::Ai::AuditConversationsJob). It runs with the audit off
# too, rates just those conversations and is limited by their number instead
# of the daily limit. A review marked to be rated again is rated again; when
# the new rating fails, the old one stays, still marked.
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
  end

  # run (CrmAiBackgroundRun, optional) gets the counts shown in Uso da IA >
  # Em segundo plano: what was rated and the suggestions created (added to
  # what the run already counted, so one run may rate several days).
  def perform(run: nil)
    @run = run
    @calls = @saved = @suggested = 0
    reason = skip_reason
    return 0.tap { stop!(reason) } if reason

    rate_all(subjects.conversations) && rate_all(subjects.calls)
    @run&.assign_attributes(items_processed: @run.items_processed + @saved, items_created: @run.items_created + @suggested)
    @saved
  end

  # Whether the run stopped before the end (nothing to rate with, a blocked
  # account or the limit): a run of several days stops too.
  def stopped?
    @stopped == true
  end

  private

  # A run that already rated other days is not a skipped run.
  def stop!(reason)
    @stopped = true
    @run.skip!(reason) if @run&.items_processed&.zero?
  end

  def setting
    @setting ||= CrmAiAuditSetting.for(@account)
  end

  def criteria
    @criteria ||= CrmAiAuditCriterion.where(account_id: @account.id).active.ordered.to_a
  end

  def subjects
    @subjects ||= Crm::Ai::AuditSubjects.new(@account, setting, @date, only: @only)
  end

  def prompt
    @prompt ||= Crm::Ai::AuditPrompt.new(criteria, instructions: CrmAiTeamAgent.instructions_section(@account, CrmAiTeamAgent::AUDITOR))
  end

  def rules
    @rules ||= Crm::Ai::AuditRule.new(@account)
  end

  def skip_reason
    return 'audit_off' unless @only || (setting.persisted? && setting.enabled?)
    return 'no_criteria' if criteria.empty?

    Crm::Ai::Client.account_blocked_reason(@account)&.to_s
  end

  # false when the run stopped (daily limit or a blocked account).
  def rate_all(list)
    list.each do |subject|
      next if rate(subject)

      @stopped = true
      return false
    end
    true
  end

  def rate(subject)
    return save_call_data(subject) if subject.lines.blank?
    return false if @calls >= limit

    @calls += 1
    result = ask(subject)
    return false if result.account_blocked?

    store(subject, result) unless result.blocked?
    true
  end

  def limit
    @only ? @only.size : setting.daily_limit
  end

  def ask(subject)
    Crm::Ai::Client.new(account: @account, feature: FEATURE, source: subject.record, conversation: subject.conversation,
                        agent: subject.crm_ai_agent)
                   .chat(prompt: prompt.prompt(subject), system: prompt.system(subject), temperature: TEMPERATURE,
                         max_tokens: MAX_TOKENS)
  end

  def store(subject, result)
    answer = result.ok? ? prompt.parse(result.content) : nil
    score = answer && prompt.weighted(answer[:scores])
    return save(subject, status: 'error').tap { @run&.add_detail(:errors) } if score.nil?

    save(subject, status: 'rated', score: score, **answer.slice(:scores, :summary, :improvement, :excerpt))
    @run&.add_detail(subject.channel == 'call' ? :calls : :conversations)
    suggest_rule(subject, answer[:rule])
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
  # failed new rating keeps the old one (and its mark).
  def save(subject, status:, **attributes)
    review = CrmAiAuditReview.find_or_initialize_by(account_id: @account.id, report_date: @date, subject: subject.record)
    return if review.persisted? && (review.reaudit_requested_at.nil? || status == 'error')

    review.update!(conversation: subject.conversation, agent_id: subject.agent_id, crm_ai_agent: subject.crm_ai_agent,
                   handled_by: subject.handled_by, channel: subject.channel, call_data: subject.call_data || {}, status: status,
                   reaudit_requested_at: nil, **BLANK_RATING, **attributes)
    @saved += 1
  rescue ActiveRecord::RecordNotUnique
    nil
  end
end
