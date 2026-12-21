# Every minute: wakes the macros whose silence is complete, and the passes cut by
# a restart. Each run is moved by its own job, so a slow one never holds the others.
class Macros::TickJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_SIZE = 500

  def perform
    MacroRun.due.order(:wake_at, :id).limit(BATCH_SIZE).ids.each { |run_id| Macros::AdvanceRunJob.perform_later(run_id) }
  end
end
