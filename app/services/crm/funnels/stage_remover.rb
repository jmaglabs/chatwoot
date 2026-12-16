# Deletes a stage. Cards still in it must go to another stage of the same
# funnel (appended at the end of that column, with a history entry each).
class Crm::Funnels::StageRemover
  class Error < StandardError; end

  def initialize(stage:, move_to_stage: nil)
    @stage = stage
    @funnel = stage.funnel
    @move_to_stage = move_to_stage
  end

  def perform
    @funnel.with_lock do
      raise Error, 'last_stage' if @funnel.stages.count <= 1

      move_tasks if CrmTask.exists?(stage_id: @stage.id)
      @stage.tasks.reset
      @stage.destroy!
      ids = @funnel.stages.reload.map(&:id)
      CrmFunnelStage.where(id: ids).update_all(['position = array_position(ARRAY[?]::bigint[], id) - 1', ids]) # rubocop:disable Rails/SkipsModelValidations
    end
  end

  private

  def move_tasks
    raise Error, 'stage_has_tasks' if @move_to_stage.blank?
    raise Error, 'move_target_invalid' if @move_to_stage.funnel_id != @funnel.id || @move_to_stage.id == @stage.id

    moving_ids = CrmTask.where(stage_id: @stage.id).ordered.pluck(:id)
    target_ids = CrmTask.where(stage_id: @move_to_stage.id).ordered.pluck(:id)
    bulk_move(moving_ids, Time.current)
    CrmTask.renumber!(target_ids + moving_ids)
  end

  # rubocop:disable Rails/SkipsModelValidations
  def bulk_move(task_ids, now)
    CrmTask.where(id: task_ids).update_all(
      stage_id: @move_to_stage.id, stage_entered_at: now, closed_at: @move_to_stage.closing? ? now : nil, updated_at: now
    )
    CrmTaskStageChange.insert_all(task_ids.map { |task_id| history_row(task_id, now) })
  end
  # rubocop:enable Rails/SkipsModelValidations

  def history_row(task_id, now)
    {
      account_id: @funnel.account_id, funnel_id: @funnel.id, task_id: task_id,
      from_stage_id: @stage.id, to_stage_id: @move_to_stage.id,
      user_id: Current.user.is_a?(User) ? Current.user.id : nil, changed_at: now
    }
  end
end
