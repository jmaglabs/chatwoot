# Analista: answers questions about the numbers of the account and writes
# short reports. Read only: it never changes anything.
#
# The numbers come from Crm::AiTeam::AnalystData (totals only, no customer
# text). With the AI of the account ready, the model writes the answer from
# them; without it (off, no key, monthly limit reached) the Analista still
# answers with the main numbers, written here, and says why.
class Crm::AiTeam::Agents::Analyst
  KIND = 'analyst'.freeze
  MAX_TOKENS = 900

  SYSTEM = <<~PROMPT.freeze
    You are the Analyst of the AI team of a customer service and sales platform (Chatwoot).
    You answer questions of the team about the numbers of their account and write short reports.
    Rules:
    - Use only the numbers in DATA below. Never invent a number. If what was asked is not in DATA, say so plainly
      and say what you can show instead.
    - Answer in %<language>s, in plain words for people who are not technical, short: a first sentence with the
      answer, then at most 6 bullets. Use Markdown bullets and **bold** for the key numbers. No tables wider than 3 columns.
    - Compare with the previous period when DATA has it (fields *_previous_period), with the change in percent.
    - Times are in minutes; money of funnels is in the account currency; AI cost is in US dollars.
    - Never give names of customers, phone numbers or e-mails (DATA has none).
    - Emails live in the Webmail: DATA does not count email conversations or messages.
    - End with one suggestion of a next step when it helps, in one line starting with "Próximo passo:" (or "Next step:" in English).
    DATA (period %<period>s, time zone %<timezone>s):
    %<data>s
  PROMPT

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, history: [])
    period = Crm::AiTeam::Period.parse(question, @account)
    data = Crm::AiTeam::AnalystData.new(@account, period).build
    reply = ai_answer(question, history, data, period) || fallback(data, period, @blocked_reason)
    reply.actions = actions(question)
    reply.payload = { period: period.key }
    reply
  end

  private

  def ai_answer(question, history, data, period)
    client = Crm::AiTeam.client(@account, source: CrmAiTeamAgent.for(@account, KIND))
    @blocked_reason = Crm::AiTeam.provider_for(@account) ? client.blocked_reason : :provider_missing
    return if @blocked_reason

    result = client.chat(messages: history, prompt: question, system: system_prompt(data, period), temperature: 0.2,
                         max_tokens: MAX_TOKENS)
    return Crm::AiTeam::Reply.new(content: result.content.to_s.strip) if result.ok?

    @blocked_reason = result.blocked_reason || result.error_code
    nil
  end

  def system_prompt(data, period)
    [format(SYSTEM, language: language, period: period.label, timezone: data.dig(:period, :timezone), data: data.to_json),
     CrmAiTeamAgent.instructions_section(@account, KIND)].compact.join("\n")
  end

  def language
    @account.locale.to_s.start_with?('pt') ? 'Brazilian Portuguese' : 'the language of the question'
  end

  # The main numbers, written without the AI.
  def fallback(data, period, reason)
    lines = fallback_lines(data, period) + ['', I18n.t("crm_ai_team.analyst.fallback.why.#{why_key(reason)}")]
    Crm::AiTeam::Reply.new(content: lines.join("\n"), status: 'blocked', error_code: reason.to_s.presence)
  end

  def fallback_lines(data, period)
    conversations = data[:conversations]
    leads = data[:leads]
    [
      I18n.t('crm_ai_team.analyst.fallback.title', period: period.label),
      I18n.t('crm_ai_team.analyst.fallback.conversations', created: conversations[:created], resolved: conversations[:resolved],
                                                           previous: conversations[:created_previous_period]),
      I18n.t('crm_ai_team.analyst.fallback.open_now', open: conversations[:open_now], pending: conversations[:pending_now],
                                                      unassigned: conversations[:unassigned_open_now]),
      I18n.t('crm_ai_team.analyst.fallback.messages', received: data.dig(:messages, :received), sent: data.dig(:messages, :sent)),
      first_response_line(data),
      I18n.t('crm_ai_team.analyst.fallback.leads', new: leads[:new], customers: leads[:became_customers], lost: leads[:lost]),
      I18n.t('crm_ai_team.analyst.fallback.ai', turns: data.dig(:ai, :turns), handoffs: data.dig(:ai, :handoffs))
    ].compact
  end

  def first_response_line(data)
    minutes = data.dig(:response_times, :first_response_avg_minutes)
    I18n.t('crm_ai_team.analyst.fallback.first_response', minutes: minutes) if minutes
  end

  def why_key(reason)
    case reason&.to_sym
    when :disabled then 'disabled'
    when :provider_missing then 'provider_missing'
    when :over_budget then 'over_budget'
    else 'failed'
    end
  end

  def actions(question)
    [
      { type: 'link', label: I18n.t('crm_ai_team.actions.open_reports'), route: 'account_overview_reports' },
      { type: 'schedule', label: I18n.t('crm_ai_team.actions.schedule_daily', hour: 8), agent_kind: KIND,
        prompt: question.to_s.truncate(CrmAiTeamSchedule.columns_hash['prompt'].limit), hour: 8 }
    ]
  end
end
