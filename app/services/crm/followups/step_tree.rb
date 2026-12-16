# Read-only view over the step tree of a follow-up flow.
#
# The tree is an array of step hashes. `condition` steps hold two child
# sequences (`yes`, `no`) and `classify_reply` steps one per branch key under
# `branches`. Every step has a unique `id`, which is what runs store in their
# cursor: the position is looked up again on each pass, so editing a flow never
# leaves a run pointing at the wrong step.
class Crm::Followups::StepTree
  TYPES = %w[wait send_message condition classify_reply action repeat end].freeze
  BRANCHING_TYPES = %w[condition classify_reply].freeze
  CONDITION_BRANCHES = %w[yes no].freeze
  FIXED_REPLY_BRANCHES = %w[other no_reply].freeze

  # Where a step lives: its sequence, its index in it, the branching step that
  # owns that sequence (nil at the root), the branch key and the depth (1 = root).
  Location = Struct.new(:step, :sequence, :index, :parent_id, :branch, :depth, keyword_init: true)

  attr_reader :steps

  def initialize(steps)
    @steps = steps.is_a?(Array) ? steps : []
    @locations = {}
    index_sequence(@steps, parent_id: nil, branch: nil, depth: 1)
  end

  # Child sequences of a step as [[branch_key, array], ...]. Non-array values
  # are skipped (the validator reports them).
  def self.children(step)
    return [] unless step.is_a?(Hash)

    pairs = case step['type']
            when 'condition' then CONDITION_BRANCHES.map { |key| [key, step[key]] }
            when 'classify_reply' then reply_branch_pairs(step['branches'])
            else []
            end
    pairs.select { |_key, sequence| sequence.is_a?(Array) }
  end

  def self.reply_branch_pairs(branches)
    branches.is_a?(Hash) ? branches.map { |key, sequence| [key.to_s, sequence] } : []
  end

  def find(step_id)
    @locations[step_id.to_s]&.step
  end

  def location(step_id)
    @locations[step_id.to_s]
  end

  def step_ids
    @locations.keys
  end

  def first_step_id
    first = @steps.first
    first['id'] if first.is_a?(Hash)
  end

  # First step of a branch of `step_id`, or the step after the branching step
  # when the branch is empty or missing.
  def branch_entry(step_id, branch)
    sequence = self.class.children(find(step_id)).to_h[branch.to_s]
    first = sequence&.first
    first.is_a?(Hash) ? first['id'] : next_after(step_id)
  end

  # Id of the step that runs after `step_id` finishes; nil means the flow ended.
  def next_after(step_id)
    loc = location(step_id)
    return nil if loc.nil?

    following = loc.sequence[loc.index + 1]
    return following['id'] if following.is_a?(Hash)

    loc.parent_id.nil? ? nil : next_after(loc.parent_id)
  end

  # Ids of the branching steps that contain `step_id`, outermost first.
  def ancestor_ids(step_id)
    ids = []
    parent = location(step_id)&.parent_id
    while parent
      ids.unshift(parent)
      parent = location(parent)&.parent_id
    end
    ids
  end

  # Steps a `repeat` may jump back to: the earlier steps of its own sequence and,
  # for each enclosing branching step, that step and the steps before it.
  def repeat_targets(step_id)
    loc = location(step_id)
    return [] if loc.nil?

    targets = loc.sequence.first(loc.index).filter_map { |step| step['id'] if step.is_a?(Hash) }
    ancestor_ids(step_id).each do |ancestor_id|
      ancestor = location(ancestor_id)
      targets.concat(ancestor.sequence.first(ancestor.index + 1).filter_map { |step| step['id'] if step.is_a?(Hash) })
    end
    targets.uniq
  end

  def size
    @locations.size
  end

  def max_depth
    @locations.values.map(&:depth).max || 0
  end

  private

  def index_sequence(sequence, parent_id:, branch:, depth:)
    sequence.each_with_index do |step, index|
      next unless step.is_a?(Hash)

      id = step['id'].to_s
      @locations[id] ||= Location.new(step: step, sequence: sequence, index: index, parent_id: parent_id, branch: branch, depth: depth)
      self.class.children(step).each do |key, child_sequence|
        index_sequence(child_sequence, parent_id: id, branch: key, depth: depth + 1)
      end
    end
  end
end
