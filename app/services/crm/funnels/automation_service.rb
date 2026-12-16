# Opt-in funnel automations. Every write runs with Current.executed_by set to
# the funnel, so the events it causes carry the funnel as performer. The
# handlers skip events performed by a funnel where a loop could start
# (task done -> resolve conversation -> win task -> ...), and every step also
# checks the current state before acting.
class Crm::Funnels::AutomationService
  # 1 + 2: new conversation in a linked inbox -> card in the first open stage.
  def conversation_created(conversation)
    funnels = CrmFunnel.where(account_id: conversation.account_id, auto_create_tasks: true)
                       .where(id: CrmFunnelInbox.where(inbox_id: conversation.inbox_id).select(:funnel_id))
    funnels.find_each { |funnel| safely(funnel) { create_task(funnel, conversation) } }
  end

  # 5: conversation resolved -> open cards of the conversation go to the won stage.
  def conversation_resolved(conversation, performed_by: nil)
    return if performed_by.is_a?(CrmFunnel)

    CrmTask.open_tasks.where(conversation_id: conversation.id).includes(:funnel).find_each do |task|
      funnel = task.funnel
      next unless funnel.win_task_on_conversation_resolved

      won_stage = funnel.won_stage
      next if won_stage.blank?

      safely(funnel) { as_funnel(funnel) { task.place!(won_stage, 0) } }
    end
  end

  # 3: card got an assignee -> assign the conversation when it has nobody yet.
  def task_assigned(task)
    funnel = task.funnel
    conversation = task.conversation
    agent = task.assignee
    return unless funnel.auto_assign_conversation && conversation.present? && agent.present?
    return if conversation.assignee_id.present?
    return unless conversation.inbox.assignable_agents.include?(agent)

    safely(funnel) { as_funnel(funnel) { conversation.update!(assignee: agent) } }
  end

  # 4: card entered a won/lost stage -> resolve the conversation.
  def task_closed(task, performed_by: nil)
    return if performed_by.is_a?(CrmFunnel)

    funnel = task.funnel
    conversation = task.conversation
    return unless funnel.resolve_conversation_on_task_done && conversation.present? && task.stage.closing?
    return if conversation.resolved?

    safely(funnel) { as_funnel(funnel) { conversation.update!(status: :resolved) } }
  end

  private

  def create_task(funnel, conversation)
    return if funnel.tasks.exists?(conversation_id: conversation.id)

    stage = funnel.first_open_stage
    return if stage.blank?

    as_funnel(funnel) do
      task = funnel.tasks.new(account_id: funnel.account_id, conversation: conversation,
                              title: Crm::Funnels::TaskTitle.for(conversation))
      task.assignee = funnel.next_round_robin_assignee! if funnel.auto_assign_task
      task.place!(stage, 0)
    end
  end

  def as_funnel(funnel)
    previous = Current.executed_by
    Current.executed_by = funnel
    yield
  ensure
    Current.executed_by = previous
  end

  def safely(funnel)
    yield
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => e
    Rails.logger.warn("[CRM funnels] automation skipped for funnel #{funnel.id}: #{e.message}")
  end
end
