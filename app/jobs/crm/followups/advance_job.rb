# Moves one follow-up run forward (start or wake-up). Safe to run twice: the
# runner re-checks the run under its row lock. After repeated errors the run is
# marked as failed instead of retrying forever.
class Crm::Followups::AdvanceJob < ApplicationJob
  queue_as :medium

  retry_on StandardError, wait: 30.seconds, attempts: 3 do |job, error|
    Crm::Followups::Jobs.give_up(job.arguments.first, error)
  end

  def perform(run_id)
    run = CrmFollowupRun.find_by(id: run_id)
    return if run.nil? || !run.active?

    Crm::Followups::Runner.new(run).advance!
  end
end
