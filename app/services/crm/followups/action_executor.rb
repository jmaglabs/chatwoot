# Runs the `action` step of a follow-up on the run's conversation, always inside
# the run's account. Writes happen as the flow (Current.executed_by), without a
# user. Returns a detail hash for the timeline; raises ActionError with a short
# code when the action cannot be done (the runner records it and moves on).
class Crm::Followups::ActionExecutor
  class ActionError < StandardError; end

  def initialize(run, step)
    @run = run
    @step = step
    @conversation = run.conversation
    @account_id = run.account_id
  end

  # Actions of a module that is off for the account (funnels, alerts of the AI
  # agents). open_case is the legacy name of handoff_alert: cases are opened
  # by the AI only, so an old "open a case" step raises a handoff alert.
  MODULE_ACTIONS = { 'move_stage' => 'crm_funnels', 'handoff_alert' => 'ai_agents', 'open_case' => 'ai_agents' }.freeze

  def call
    ensure_module_on!
    as_flow do
      case @step['kind']
      when 'move_stage' then move_stage
      when 'add_label' then add_label
      when 'assign' then assign
      when 'resolve' then resolve
      when 'handoff_alert', 'open_case' then handoff_alert
      else raise ActionError, 'unknown_action'
      end
    end
  rescue ActiveRecord::RecordInvalid => e
    raise ActionError, e.record.errors.full_messages.first.to_s.truncate(120)
  end

  private

  def ensure_module_on!
    module_name = MODULE_ACTIONS[@step['kind']]
    raise ActionError, AccountModules::DISABLED_CODE if module_name && !AccountModules.enabled?(@run.account, module_name)
  end

  def move_stage
    funnel = CrmFunnel.find_by(id: integer('funnel_id'), account_id: @account_id)
    stage = funnel&.stages&.find_by(id: integer('stage_id'))
    raise ActionError, 'stage_missing' if stage.nil?

    task = funnel.tasks.find_by(conversation_id: @conversation.id)
    return { kind: 'move_stage', stage: stage.name, changed: false } if task && task.stage_id == stage.id

    task ||= funnel.tasks.new(account_id: @account_id, conversation: @conversation, title: Crm::Funnels::TaskTitle.for(@conversation))
    task.place!(stage, 0)
    { kind: 'move_stage', funnel: funnel.name, stage: stage.name, changed: true }
  end

  def add_label
    label = @step['label'].to_s
    @conversation.add_labels([label]) unless @conversation.label_list.include?(label)
    { kind: 'add_label', label: label }
  end

  def assign
    if @step['user_id'].present?
      assign_agent
    else
      team = Team.find_by(id: integer('team_id'), account_id: @account_id)
      raise ActionError, 'team_missing' if team.nil?

      @conversation.update!(team: team)
      { kind: 'assign', team: team.name }
    end
  end

  def assign_agent
    agent = User.joins(:account_users).find_by(id: integer('user_id'), account_users: { account_id: @account_id })
    raise ActionError, 'agent_missing' if agent.nil?
    raise ActionError, 'agent_not_in_inbox' unless @conversation.inbox.assignable_agents.include?(agent)

    @conversation.update!(assignee: agent)
    { kind: 'assign', agent: agent.name }
  end

  def resolve
    @conversation.update!(status: :resolved) unless @conversation.resolved?
    { kind: 'resolve' }
  end

  # Passes the conversation to people: an open handoff shows in the Central de
  # alertas and keeps the AI quiet there until someone gives it back. When the
  # conversation already waits for a person, nothing new is created.
  def handoff_alert
    title = @step['title'].to_s.strip
    handoff = Crm::AiAgents::Handoff.new(agent: nil, conversation: @conversation, reason: 'followup',
                                         summary: alert_summary(title)).perform
    { kind: 'handoff_alert', handoff_id: handoff&.id, title: title, created: handoff.present? }
  end

  def alert_summary(title)
    flow = @run.flow
    I18n.with_locale(flow.account.locale.presence || I18n.default_locale) do
      I18n.t('crm_followups.alert_summary', title: title, flow: flow.name)
    end
  end

  def integer(key)
    Crm::Followups::StepsValidator.integer(@step[key])
  end

  def as_flow
    previous = Current.executed_by
    Current.executed_by = @run.flow
    yield
  ensure
    Current.executed_by = previous
  end
end
