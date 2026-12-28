# The steps of a follow-up flow, as run by Crm::Followups::Runner. Each
# `execute_<type>` returns what the runner does next:
#   [:next]                     go to the step after this one
#   [:goto, step_id]            jump to a step (branch entry or repeat target)
#   [:wait, time]               stop here until `time` (or a reply)
#   [:finish, status, reason]   end the run
module Crm::Followups::StepExecutors
  private

  def execute(step)
    send("execute_#{step['type']}", step)
  end

  def execute_wait(step)
    if pending?(step)
      return [:wait, run.wake_at] if run.wake_at.present? && run.wake_at > @now

      record(step, 'wait_finished')
      return [:next]
    end

    wake_at = @now + Crm::Followups::StepsValidator.wait_duration(step)
    mark_pending(step)
    record(step, 'wait_started', until: wake_at.iso8601)
    [:wait, wake_at]
  end

  def execute_send_message(step)
    content = Crm::Followups::Template.render(step['content'], conversation)
    if content.blank?
      record(step, 'message_skipped', reason: 'empty')
      return [:next]
    end

    queued = Crm::Outbound.enqueue(conversation: conversation, content: content,
                                   source_type: Crm::Followups::Runner::SOURCE_TYPE, source_id: run.id)
    record(step, 'message_queued', preview: content.truncate(200), bubbles: Array(queued).size)
    [:next]
  end

  def execute_condition(step)
    result = Crm::Followups::ConditionCheck.new(run, step).met?
    record(step, 'condition_checked', rule: step['rule'], result: result)
    [:goto, graph.branch_entry(step['id'], result ? 'yes' : 'no')]
  end

  def execute_classify_reply(step)
    if pending?(step)
      return [:wait, run.wake_at] if run.wake_at.present? && run.wake_at > @now

      record(step, 'no_reply')
      return [:goto, graph.branch_entry(step['id'], 'no_reply')]
    end

    wake_at = @now + Crm::Followups::StepsValidator.wait_duration(step['wait_up_to'])
    mark_pending(step, 'awaiting_reply_since' => @now.iso8601)
    record(step, 'reply_awaited', until: wake_at.iso8601)
    [:wait, wake_at]
  end

  def execute_action(step)
    detail = ActiveRecord::Base.transaction(requires_new: true) do
      Crm::Followups::ActionExecutor.new(run, step).call
    end
    record(step, 'action_done', detail)
    [:next]
  rescue Crm::Followups::ActionExecutor::ActionError, ActiveRecord::ActiveRecordError => e
    record(step, 'action_failed', kind: step['kind'], error: e.message.to_s.truncate(120))
    [:next]
  end

  def execute_repeat(step)
    id = step['id']
    max_times = Crm::Followups::StepsValidator.integer(step['max_times']).to_i
    count = run.repeat_counts[id].to_i
    if count >= max_times
      record(step, 'repeat_exhausted', max_times: max_times)
      return [:next]
    end

    run.repeat_counts = run.repeat_counts.merge(id => count + 1)
    record(step, 'repeat_jump', target_step_id: step['target_step_id'], count: count + 1, max_times: max_times)
    [:goto, step['target_step_id']]
  end

  def execute_end(_step)
    [:finish, :completed, 'end_step']
  end
end
