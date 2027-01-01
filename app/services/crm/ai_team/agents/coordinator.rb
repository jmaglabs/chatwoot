# Agente geral: talks with the owner about the month. It reads the goals, the
# numbers and the team of AI agents (Crm::AiTeam::Coordinator::Context), answers
# and splits the work in tasks, one for the agent that fits each. One call to
# the AI of the account per request; each task is another one, made when the
# agent writes its delivery (CrmAiDelivery).
#
# "Só sugere" (the default): the plan is a proposal a person approves. "Age
# sozinho": the tasks are handed out at once, within the limits of the agent and
# of deliveries a day. Nothing is published or sent either way.
class Crm::AiTeam::Agents::Coordinator
  KIND = 'coordinator'.freeze
  MAX_TOKENS = 3_000
  TEMPERATURE = 0.4

  def initialize(account:, user:)
    @account = account
    @user = user
  end

  def answer(question, history: [])
    client = Crm::AiTeam.client(@account, source: agent)
    reason = Crm::AiTeam.provider_for(@account) ? client.blocked_reason : :provider_missing
    return ai_blocked(reason) if reason

    @question = question.to_s
    context = Crm::AiTeam::Coordinator::Context.new(@account)
    result = client.chat(messages: history, prompt: question.to_s, system: context.system, temperature: TEMPERATURE,
                         max_tokens: MAX_TOKENS)
    return ai_blocked(result.blocked_reason || result.error_code || 'failed', status: 'error') unless result.ok?

    respond(Crm::AiTeam::Coordinator::Answer.parse(result.content, context.agents), context)
  end

  private

  def agent
    @agent ||= CrmAiTeamAgent.for(@account, KIND)
  end

  def respond(data, context)
    return ai_blocked('invalid_answer', status: 'error') if data.nil?
    return team_missing(data) if context.agents.empty?
    return Crm::AiTeam::Reply.new(content: data.text) if data.tasks.empty?

    hand_out_alone(data) || propose(data)
  end

  def team_missing(data)
    store = { type: 'link', label: t('actions.open_store'), route: 'crm_ai_agents_store' }
    Crm::AiTeam::Reply.new(content: [data.text.presence, t('no_agents')].compact.join("\n\n"), actions: [store])
  end

  def propose(data)
    count = data.tasks.size
    label = t('actions.approve', count: count)
    Crm::AiTeam::Reply.new(
      content: content(data, t('rules')),
      actions: [decision('approve', label, 'handed_out'), list(data.tasks), decision('reject', t('actions.reject'), 'discarded')],
      activity_kind: 'proposal', activity_status: 'proposed', payload: { action: 'delegate', tasks: data.tasks, approve_label: label }
    )
  end

  # nil when a person has to approve the plan. The action is logged inside the
  # same lock as the count, so that requests at the same moment never pass the
  # limits of the agent together.
  def hand_out_alone(data)
    return unless may_act?

    CrmAiDelivery.with_automatic_left(@account) do |left|
      next unless within_limits?(data.tasks.size, left)

      count = Crm::AiTeam::Coordinator::Approval.hand_out(@account, data.tasks, user: @user, automatic: true)
      handed_out(data, count).tap { |reply| reply.activity = record(reply) }
    end
  end

  def handed_out(data, count)
    notice = t('handed_out', count: count)
    Crm::AiTeam::Reply.new(
      content: content(data, notice),
      actions: [list(data.tasks), Crm::AiTeam::Coordinator::Approval.deliveries_link],
      activity_kind: 'action', activity_status: 'done', payload: { action: 'delegate', tasks: data.tasks },
      result: { 'notice' => notice }
    )
  end

  # The Central completes this row with the chat it came from.
  def record(reply)
    CrmAiTeamActivity.create!(account: @account, agent_kind: KIND, user: @user, summary: @question, kind: reply.activity_kind,
                              status: reply.activity_status, payload: reply.payload, result: reply.result)
  end

  def content(data, closing)
    lines = data.tasks.map.with_index(1) { |task, index| "#{index}. **#{safe(task['agent_name'])}**: #{safe(task['title'])}" }
    [data.text.presence, lines.join("\n"), closing].compact.join("\n\n")
  end

  def list(tasks)
    items = tasks.map { |task| { name: "#{task['agent_name']}: #{task['title']}", detail: task['request'] } }
    { type: 'list', label: t('actions.list'), items: items }
  end

  def within_limits?(count, left)
    return false if left < count

    done = CrmAiTeamActivity.where(account_id: @account.id, agent_kind: KIND).counted_actions
    done.where(created_at: today..).count < agent.daily_limit &&
      done.where(created_at: Crm::Ai::Budget.new(@account).month_range.first..).count < agent.monthly_limit
  end

  def may_act?
    return false if agent.autonomy != 'auto' || !agent.enabled?

    !agent.business_hours_only || Crm::AiTeam.business_hours?(@account)
  end

  def today
    Time.current.in_time_zone(Crm::AiTeam.timezone(@account)).beginning_of_day
  end

  def safe(text)
    text.to_s.gsub(/[\\`*_\[\]<>|#]/) { |char| "\\#{char}" }
  end

  def decision(type, label, done)
    { type: type, label: label, done_label: t("decision.#{done}") }
  end

  def ai_blocked(reason, status: 'blocked')
    key = %w[provider_missing disabled over_budget].include?(reason.to_s) ? reason.to_s : 'failed'
    settings = { type: 'link', label: t('actions.open_settings'), route: 'settings_ai' }
    Crm::AiTeam::Reply.new(content: t("blocked.#{key}"), status: status, error_code: reason.to_s,
                           actions: key == 'failed' ? [] : [settings])
  end

  def t(key, **)
    I18n.t("crm_ai_team.coordinator.#{key}", **)
  end
end
