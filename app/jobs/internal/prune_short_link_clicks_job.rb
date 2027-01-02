class Internal::PruneShortLinkClicksJob < ApplicationJob
  queue_as :scheduled_jobs

  # It runs every hour: what one run leaves, the next one takes.
  BUDGET = 10.minutes

  def perform
    ShortLinkClick.forget(ShortLinkClick.where(created_at: ...ShortLinkClick::KEPT_FOR.ago), budget: BUDGET)
  end
end
