# Feed de Atividades: what happened in the CRM, newest first, read from the
# tables that already keep the history. Nothing new is stored.
#
#   tasks      card created, moved, won or lost (crm_task_stage_changes)
#   ai         AI passed a conversation to a person, or got it back (crm_ai_handoffs)
#   leads      contact marked or unmarked as lead (crm_lead_marks), or with
#              another situation or temperature (crm_lead_changes)
#   followups  follow-up started or ended (crm_followup_runs)
#
# Each source returns at most `page * PER_PAGE + 1` rows, so merging them and
# cutting the page is exact; pages stop at MAX_PAGE.
class Crm::ActivityFeed
  GROUPS = %w[tasks ai leads followups].freeze
  PER_PAGE = 30
  MAX_PAGE = 20

  Event = Struct.new(:key, :kind, :group, :at, :actor, :data, keyword_init: true)

  def initialize(account:, group: nil, page: 1)
    @account = account
    @group = GROUPS.include?(group) ? group : nil
    @page = page.to_i.clamp(1, MAX_PAGE)
  end

  attr_reader :page, :group

  def events
    @events ||= all_events.sort_by { |event| [event.at, event.key] }.reverse
  end

  def page_events
    events.slice((page - 1) * PER_PAGE, PER_PAGE) || []
  end

  def more?
    page < MAX_PAGE && events.size > page * PER_PAGE
  end

  private

  def limit
    (page * PER_PAGE) + 1
  end

  def all_events
    groups = @group ? [@group] : GROUPS
    groups.flat_map { |name| send("#{name}_events") }
  end

  def scoped(model)
    model.where(account_id: @account.id)
  end

  def latest(scope, column)
    scope.where.not(column => nil).reorder(column => :desc, :id => :desc).limit(limit)
  end

  def tasks_events
    latest(scoped(CrmTaskStageChange), :changed_at)
      .includes(:user, :funnel, :from_stage, :to_stage, :task).map do |change|
      event("stage_change-#{change.id}", task_kind(change), change.changed_at, change.user,
            task_id: change.task_id, task_title: change.task&.title, funnel_id: change.funnel_id,
            funnel_name: change.funnel&.name, from_stage: change.from_stage&.name, to_stage: change.to_stage&.name)
    end
  end

  def task_kind(change)
    return 'task_won' if change.to_stage&.won?
    return 'task_lost' if change.to_stage&.lost?

    change.from_stage_id.nil? ? 'task_created' : 'task_moved'
  end

  def ai_events
    handoffs = scoped(CrmAiHandoff).includes(:crm_ai_agent, :released_by, conversation: :contact)
    passed = latest(handoffs, :created_at).map do |handoff|
      event("handoff-#{handoff.id}", 'ai_handoff', handoff.created_at, nil, handoff_data(handoff))
    end
    returned = latest(handoffs, :released_at).map do |handoff|
      event("handoff_released-#{handoff.id}", 'ai_released', handoff.released_at, handoff.released_by, handoff_data(handoff))
    end
    passed + returned
  end

  def handoff_data(handoff)
    conversation_data(handoff.conversation).merge(reason: handoff.reason, agent_name: handoff.crm_ai_agent&.name)
  end

  def leads_events
    marks = scoped(CrmLeadMark).includes(:contact, :marked_by, :unmarked_by)
    marked = latest(marks, :marked_at).map do |mark|
      event("lead-#{mark.id}-#{mark.marked_at.to_i}", 'lead_marked', mark.marked_at, mark.marked_by, lead_data(mark))
    end
    unmarked = latest(marks, :unmarked_at).map do |mark|
      event("lead_unmarked-#{mark.id}", 'lead_unmarked', mark.unmarked_at, mark.unmarked_by, lead_data(mark))
    end
    marked + unmarked + lead_change_events
  end

  def lead_change_events
    latest(scoped(CrmLeadChange), :changed_at).includes(:contact, :user, :task).map do |change|
      event("lead_change-#{change.id}", "lead_#{change.field}_changed", change.changed_at, change.user,
            contact_id: change.contact_id, contact_name: change.contact&.name.presence, from: change.from_value, to: change.to_value,
            reason: change.reason, reason_text: change.reason_text, task_title: change.task&.title)
    end
  end

  def lead_data(mark)
    { contact_id: mark.contact_id, contact_name: mark.contact&.name.presence, origin: mark.origin, origin_name: mark.origin_name }
  end

  def followups_events
    runs = scoped(CrmFollowupRun).includes(:flow, :started_by, conversation: :contact)
    started = latest(runs, :created_at).map do |run|
      event("followup-#{run.id}", 'followup_started', run.created_at, run.started_by,
            followup_data(run).merge(reason: run.start_reason))
    end
    ended = latest(runs, :ended_at).map do |run|
      event("followup_ended-#{run.id}", 'followup_ended', run.ended_at, nil,
            followup_data(run).merge(reason: run.end_reason, status: run.status))
    end
    started + ended
  end

  def followup_data(run)
    conversation_data(run.conversation).merge(flow_id: run.flow_id, flow_name: run.flow&.name)
  end

  def conversation_data(conversation)
    { conversation_id: conversation&.display_id, contact_name: conversation&.contact&.name.presence }
  end

  # The group is the first word of the kind: task_moved belongs to tasks.
  def event(key, kind, at, actor, data)
    group = GROUPS.find { |name| name.start_with?(kind.split('_').first) }
    Event.new(key: key, kind: kind, group: group, at: at, actor: actor, data: data)
  end
end
