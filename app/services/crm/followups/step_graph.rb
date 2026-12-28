# Read-only view over the steps of a follow-up flow, saved as a graph:
#
#   { "start" => "wait_1",
#     "blocks" => [{ "id" => "wait_1", "type" => "wait", ..., "next" => "message_1", "position" => { "x" => 0, "y" => 0 } }, ...] }
#
# Every step names the step each of its exits goes to: `next`; `yes` and `no`
# (condition); one per key of `branches` (classify_reply). An exit without a
# step ends the flow. Only `repeat` goes back, through `target_step_id`, and at
# most `max_times` times. Runs keep the id of a step in their cursor, so editing
# a flow never leaves a run pointing at the wrong step.
#
# Flows saved before the board are a tree of nested lists; they are read as the
# same graph, with the same ids (see TreeConverter).
class Crm::Followups::StepGraph
  TYPES = %w[wait send_message condition classify_reply action repeat end].freeze
  CONDITION_BRANCHES = %w[yes no].freeze
  FIXED_REPLY_BRANCHES = %w[other no_reply].freeze

  # The exits of a step as [[key, id of the next step or nil], ...].
  def self.exits(step)
    pairs = case step['type']
            when 'condition' then step.slice(*CONDITION_BRANCHES).to_a
            when 'classify_reply' then step['branches'].is_a?(Hash) ? step['branches'].to_a : []
            when 'end' then []
            else [['next', step['next']]]
            end
    pairs.map { |key, target| [key, target.presence] }
  end

  attr_reader :blocks

  def initialize(steps)
    steps = Crm::Followups::TreeConverter.call(steps) if steps.is_a?(Array)
    steps = {} unless steps.is_a?(Hash)
    @start = steps['start'].presence
    @blocks = steps['blocks'].is_a?(Array) ? steps['blocks'].grep(Hash) : []
    # The first one wins when an id is repeated.
    @by_id = @blocks.each_with_object({}) { |step, by_id| by_id[step['id']] ||= step }
  end

  def to_h
    { 'start' => @start, 'blocks' => @blocks }
  end

  def find(step_id)
    @by_id[step_id]
  end

  # Nil when the flow does nothing: no steps, or none linked to the start.
  def first_step_id
    @start if @by_id.key?(@start)
  end

  def size
    @blocks.size
  end

  def repeated_ids?
    @by_id.size < @blocks.size
  end

  # Id of the step that runs after `step_id` finishes; nil means the flow ended.
  def next_after(step_id)
    exit_of(step_id, 'next')
  end

  # First step of a branch of `step_id`; nil means the flow ended.
  def branch_entry(step_id, branch)
    exit_of(step_id, branch)
  end

  # The steps `step_id` leads to, itself included. The way back of `repeat`
  # does not count: it returns to steps that already lead to it.
  def ids_from(step_id)
    found = {}
    pending = [step_id]
    until pending.empty?
      id = pending.pop
      next if found.key?(id) || !@by_id.key?(id)

      found[id] = true
      pending.concat(self.class.exits(find(id)).map(&:last))
    end
    found.keys
  end

  # Steps the start does not lead to: they never run.
  def loose_ids
    @by_id.keys - ids_from(@start)
  end

  # The step whose exit closes a loop, or nil. Depth first, from the start, so
  # the step is the one that goes back. Without recursion.
  def loop_id
    visited = {}
    [@start, *@by_id.keys].each do |id|
      found = loop_from(id, visited)
      return found if found
    end
    nil
  end

  private

  def exit_of(step_id, key)
    step = find(step_id)
    self.class.exits(step).to_h[key.to_s] if step
  end

  # visited: id => :open (on the path) or :done.
  def loop_from(start, visited)
    stack = [[start, nil]]
    until stack.empty?
      id, from = stack.pop
      next visited[id] = :done if from == :leave
      return from if visited[id] == :open
      next if visited[id] || !@by_id.key?(id)

      visited[id] = :open
      stack << [id, :leave]
      stack.concat(self.class.exits(find(id)).map { |_key, target| [target, id] })
    end
    nil
  end
end
