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
class Crm::Ai::DailyAudit
  FEATURE = 'daily_audit'.freeze
  MAX_TOKENS = 700
  TEMPERATURE = 0.1

  def initialize(account, date:, now: Time.current)
    @account = account
    @date = date
    @now = now
  end

  # run (CrmAiBackgroundRun, optional) gets the counts shown in Uso da IA >
  # Em segundo plano: what was rated and the suggestions created.
  def perform(run: nil)
    @run = run
    reason = skip_reason
    return 0.tap { @run&.skip!(reason) } if reason

    @calls = @saved = @suggested = 0
    rate_all(subjects.conversations) && rate_all(subjects.calls)
    @run&.assign_attributes(items_processed: @saved, items_created: @suggested)
    @saved
  end

  private

  def setting
    @setting ||= CrmAiAuditSetting.for(@account)
  end

  def criteria
    @criteria ||= CrmAiAuditCriterion.where(account_id: @account.id).active.ordered.to_a
  end

  def subjects
    @subjects ||= Crm::Ai::AuditSubjects.new(@account, setting, @date)
  end

  def prompt
    @prompt ||= Crm::Ai::AuditPrompt.new(criteria)
  end

  def rules
    @rules ||= Crm::Ai::AuditRule.new(@account)
  end

  def skip_reason
    return 'audit_off' unless setting.persisted? && setting.enabled?
    return 'no_criteria' if criteria.empty?

    Crm::Ai::Client.account_blocked_reason(@account)&.to_s
  end

  # false when the run stopped (daily limit or a blocked account).
  def rate_all(list)
    list.each { |subject| return false unless rate(subject) }
    true
  end

  def rate(subject)
    return save_call_data(subject) if subject.lines.blank?
    return false if @calls >= setting.daily_limit

    @calls += 1
    result = ask(subject)
    return false if result.account_blocked?

    store(subject, result) unless result.blocked?
    true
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

  def save(subject, status:, **attributes)
    CrmAiAuditReview.create!(account: @account, report_date: @date, subject: subject.record, conversation: subject.conversation,
                             agent_id: subject.agent_id, crm_ai_agent: subject.crm_ai_agent, handled_by: subject.handled_by,
                             channel: subject.channel, call_data: subject.call_data || {}, status: status, **attributes)
    @saved += 1
  rescue ActiveRecord::RecordNotUnique
    nil
  end
end
