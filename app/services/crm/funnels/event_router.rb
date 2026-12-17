# Moves cards to the stage each funnel chose for an event (CrmFunnel#event_routes).
#
#   Crm::Funnels::EventRouter.call(event: :customer_replied, conversation: conversation)
#   Crm::Funnels::EventRouter.call(event: 'lead_received', task: task)
#   Crm::Funnels::EventRouter.call(event: :customer_replied, conversation: c, unless_routed: 'conversation_reopened')
#
# With a conversation, every card of that conversation is checked (one per
# funnel); with a task, only that card. Rules:
# - funnels without a route for the event are left alone;
# - with `unless_routed:`, funnels that also route that other event are left
#   alone (it owns the move, e.g. a reply that reopened the conversation);
# - a card already in the target stage is not touched (idempotent);
# - closed cards (won/lost) only move on `conversation_reopened`.
#
# Moves run as the funnel (Current.executed_by), without a user, so the stage
# history shows "automatically" and the funnel automations know who did it.
# It never raises: problems are logged and the card is skipped. Returns the
# cards that moved.
class Crm::Funnels::EventRouter
  EVENTS = CrmFunnel::ROUTABLE_EVENTS
  REOPEN_EVENT = 'conversation_reopened'.freeze

  def self.call(event:, conversation: nil, task: nil, unless_routed: nil)
    new(event: event, conversation: conversation, task: task, unless_routed: unless_routed).call
  end

  def initialize(event:, conversation: nil, task: nil, unless_routed: nil)
    @event = event.to_s
    @conversation = conversation
    @task = task
    @unless_routed = unless_routed.presence&.to_s
  end

  def call
    return [] unless EVENTS.include?(@event)

    candidate_tasks.filter_map { |task| route(task) }
  rescue StandardError => e
    log_failure(e)
    []
  end

  private

  # Fresh rows from the database, always inside the account of the record
  # given, and only from funnels with a route for the event (one query).
  def candidate_tasks
    scope = base_scope
    return [] if scope.nil?

    scope = scope.joins(:funnel)
                 .where(account_id: Account.feature_crm_funnels.select(:id)) # Funnels module off: nothing moves
                 .where('crm_funnels.account_id = crm_tasks.account_id')
                 .where('(crm_funnels.event_routes ->> :event) IS NOT NULL', event: @event)
    scope = scope.where('(crm_funnels.event_routes ->> :other) IS NULL', other: @unless_routed) if @unless_routed
    scope.includes(:funnel, :stage).order(:id).to_a
  end

  def base_scope
    if @task.present?
      CrmTask.where(id: @task.id, account_id: @task.account_id)
    elsif @conversation.present?
      CrmTask.where(conversation_id: @conversation.id, account_id: @conversation.account_id)
    end
  end

  def route(task)
    funnel = task.funnel
    as_funnel(funnel) { funnel.with_lock { move_if_routed(task, funnel) } }
  rescue StandardError => e
    log_failure(e, task)
    nil
  end

  def move_if_routed(task, funnel)
    task.reload
    target = target_stage(funnel)
    return if target.blank? || target.id == task.stage_id || task.funnel_id != funnel.id
    return if task.stage.closing? && @event != REOPEN_EVENT

    task.place!(target, 0)
  end

  def target_stage(funnel)
    stage_id = funnel.route_for(@event)
    return if stage_id.blank?

    CrmFunnelStage.find_by(id: stage_id, funnel_id: funnel.id, account_id: funnel.account_id)
  end

  def as_funnel(funnel)
    previous_executor = Current.executed_by
    previous_user = Current.user
    Current.executed_by = funnel
    Current.user = nil
    yield
  ensure
    Current.executed_by = previous_executor
    Current.user = previous_user
  end

  def log_failure(error, task = nil)
    target = task ? "task #{task.id}" : "conversation #{@conversation&.id || '-'}"
    Rails.logger.warn("[CRM funnels] event route #{@event} skipped for #{target}: #{error.class}: #{error.message}")
  end
end
