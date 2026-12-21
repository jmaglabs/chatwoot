# Moves one macro run whose wait is over. Safe to run twice: the runner checks
# the run again under its row lock. After an error the next tick tries again.
class Macros::AdvanceRunJob < ApplicationJob
  queue_as :medium

  def perform(run_id)
    run = MacroRun.find_by(id: run_id)
    return if run.nil?

    Macros::Runner.new(run).advance!
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: run&.account).capture_exception
  end
end
