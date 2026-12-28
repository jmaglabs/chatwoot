# Turns the steps of a follow-up saved as a tree (a list of steps, where
# `condition` holds the lists `yes` and `no` and `classify_reply` one list per
# key of `branches`) into the graph of Crm::Followups::StepGraph. Ids stay the
# same and so does the way through: at the end of a branch the flow goes on
# with the step after the branching one, and so does an empty branch.
class Crm::Followups::TreeConverter
  def self.call(steps)
    new.call(steps)
  end

  def call(steps)
    @blocks = []
    start = convert(steps, nil)
    { 'start' => start, 'blocks' => @blocks }
  end

  private

  # Adds the steps of a list and returns the id of the first one, or `after`
  # (what comes next, when the list ends) for an empty list.
  def convert(sequence, after)
    sequence.each_with_index do |step, index|
      # Kept as it came: the validator reports it.
      next @blocks << step unless step.is_a?(Hash)

      following = sequence[index + 1]
      add(step, following.is_a?(Hash) ? following['id'] : after)
    end
    sequence.first.is_a?(Hash) ? sequence.first['id'] : after
  end

  def add(step, following)
    block = step.dup
    @blocks << block
    case step['type']
    when 'condition'
      Crm::Followups::StepGraph::CONDITION_BRANCHES.each { |key| block[key] = entry(step[key], following) }
    when 'classify_reply' then add_reply_branches(block, following)
    when 'end' then nil
    else block['next'] = following
    end
  end

  # Every category gets its exit, also the ones that had no list.
  def add_reply_branches(block, following)
    branches = block['branches'] || {}
    return unless branches.is_a?(Hash)

    keys = Array(block['categories']).grep(Hash).pluck('key') + Crm::Followups::StepGraph::FIXED_REPLY_BRANCHES
    missing = (keys.map(&:to_s) - branches.keys).index_with(nil)
    block['branches'] = branches.merge(missing).transform_values { |sequence| entry(sequence, following) }
  end

  # Anything else than a list is kept for the validator to report.
  def entry(sequence, following)
    return following if sequence.nil?

    sequence.is_a?(Array) ? convert(sequence, following) : sequence
  end
end
