# Checks of the links between steps, part of Crm::Followups::StepsValidator. A
# follow-up writes to customers on its own, so a link that closes a loop is
# refused: only `repeat` goes back, and a limited number of times.
module Crm::Followups::LinksValidation
  POSITION_LIMIT = 1_000_000

  private

  def validate_links(start)
    add(nil, :start_unknown) unless start.blank? || @graph.find(start)
    @graph.blocks.each { |step| validate_step_links(step) }
    validate_loop
    @graph.loose_ids.each { |id| add(id, :not_linked) } if @active
  end

  def validate_step_links(step)
    add(step['id'], :link_unknown) unless exits_known?(step)
    add(step['id'], :position_invalid) unless position?(step['position'])
  end

  # With a repeated id nobody knows which step a link means.
  def validate_loop
    loop_id = @graph.loop_id unless @graph.repeated_ids?
    add(loop_id, :loop) if loop_id
  end

  def exits_known?(step)
    Crm::Followups::StepGraph.exits(step).all? { |_key, target| target.nil? || @graph.find(target) }
  end

  # `repeat` goes back to a step that leads to it. One that never runs (not
  # linked yet) only needs an existing step.
  def repeat_target?(id, target)
    return false if target == id || @graph.find(target).nil?

    @graph.loose_ids.include?(id) || @graph.ids_from(target).include?(id)
  end

  def position?(position)
    return true if position.nil?

    position.is_a?(Hash) && position.keys.sort == %w[x y] &&
      position.values.all? { |value| value.is_a?(Numeric) && value.finite? && value.abs <= POSITION_LIMIT }
  end
end
