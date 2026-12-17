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

  # Actions of a module that is off for the account (funnels, cases).
  MODULE_ACTIONS = { 'move_stage' => 'crm_funnels', 'open_case' => 'support_cases' }.freeze

  def call
    ensure_module_on!
    as_flow do
      case @step['kind']
      when 'move_stage' then move_stage
      when 'add_label' then add_label
      when 'assign' then assign
      when 'resolve' then resolve
      when 'open_case' then open_case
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

  def open_case
    flow = @run.flow
    details = I18n.with_locale(flow.account.locale.presence || I18n.default_locale) do
      I18n.t('crm_followups.case_details', flow: flow.name)
    end
    support_case = SupportCase.create!(conversation: @conversation, title: @step['title'].to_s.strip, details: details)
    { kind: 'open_case', case_id: support_case.id, title: support_case.title }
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
