# What an active follow-up run does next, and when: the first thing that happens
# after its current wait (a message, an action, a check...). Read only. The
# follow-up queue and the conversation panel show the same answer.
#
#   Crm::Followups::NextStep.for_runs(runs) # => { run_id => { type: 'send_message', at: Time, ... } }
#
#   type           step type; `send_message` too for a message already in the sending queue
#   at             when it happens (nil while paused)
#   remaining      paused: seconds it still waits after being resumed
#   awaiting_reply the run waits for the customer; this happens when nobody answers
#   preview        send_message: the text, with the variables filled in
#   action         action: its kind
#   window_closed  send_message on WhatsApp: the service window will be closed by then
class Crm::Followups::NextStep
  MAX_HOPS = 100
  PREVIEW_MAX = 200

  def self.for_runs(runs)
    active = runs.select(&:active?)
    queued = CrmOutboundMessage.queued.where(source_type: Crm::Followups::Runner::SOURCE_TYPE, source_id: active.map(&:id))
                               .order(:id).group_by(&:source_id)
    active.index_by(&:id).transform_values { |run| new(run, queued: queued[run.id]).call }
  end

  def initialize(run, queued: nil, now: Time.current)
    @run = run
    @queued = Array(queued)
    @now = now
    # While paused, time stands still for the run since the pause (see Holding).
    @base = run.paused? ? run.paused_at : now
  end

  # Nil when the run ended or its step was removed from the flow.
  def call
    return unless @run.active?
    return if upcoming.nil?

    at = upcoming.delete(:at)
    remaining = [at - @base, 0].max
    result = upcoming.merge(awaiting_reply: awaiting_reply?)
    result[:window_closed] = window_closed?(@now + remaining) if result[:type] == 'send_message'
    return result.merge(at: nil, remaining: remaining.to_i) if @run.paused?

    result.merge(at: at)
  end

  private

  def upcoming
    @upcoming ||= @queued.any? ? queued_message : walk
  end

  def queued_message
    { type: 'send_message', preview: @queued.first.content.truncate(PREVIEW_MAX), at: @queued.first.scheduled_at }
  end

  def graph
    @graph ||= @run.flow.graph
  end

  def pending_step
    return @pending_step if defined?(@pending_step)

    step = @run.current_step
    @pending_step = (step if step && @run.state_value('pending_step_id') == step['id'])
  end

  def awaiting_reply?
    @queued.empty? && pending_step.present? && pending_step['type'] == 'classify_reply'
  end

  # Goes through the waits and repeats after the current step, adding up the time.
  def walk
    return finish_at(@base) if @run.cursor_step_id.blank?
    return if @run.current_step.nil?

    @counts = (@run.repeat_counts || {}).dup
    step_id, at = start
    MAX_HOPS.times do
      return finish_at(at) if step_id.nil?

      step = graph.find(step_id)
      case step['type']
      when 'wait'
        at += Crm::Followups::StepsValidator.wait_duration(step)
        step_id = graph.next_after(step_id)
      when 'repeat' then step_id = after_repeat(step)
      else return describe(step, at)
      end
    end
    nil
  end

  # Where the run goes when its current wait is over.
  def start
    return [@run.cursor_step_id, @base] if pending_step.nil?

    id = pending_step['id']
    target = pending_step['type'] == 'classify_reply' ? graph.branch_entry(id, 'no_reply') : graph.next_after(id)
    [target, @run.wake_at || @base]
  end

  def after_repeat(step)
    count = @counts[step['id']].to_i
    return graph.next_after(step['id']) if count >= Crm::Followups::StepsValidator.integer(step['max_times']).to_i

    @counts[step['id']] = count + 1
    step['target_step_id']
  end

  def finish_at(time)
    { type: 'end', at: time }
  end

  def describe(step, time)
    detail = case step['type']
             when 'send_message' then { preview: Crm::Followups::Template.render(step['content'], conversation).truncate(PREVIEW_MAX) }
             when 'action' then { action: step['kind'] }
             else {}
             end
    { type: step['type'], at: time, **detail }
  end

  def conversation
    @run.conversation
  end

  # Only reads the central WhatsApp window: the delivery decides for real.
  def window_closed?(time)
    window = Conversations::MessageWindowService.new(conversation).whatsapp_window
    return false if window.nil?

    expires_at = window.expires_at
    expires_at.nil? || expires_at <= time
  end
end
