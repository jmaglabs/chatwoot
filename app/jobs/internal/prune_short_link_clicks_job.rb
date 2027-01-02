class Internal::PruneShortLinkClicksJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    ShortLinkClick.where(created_at: ...ShortLinkClick::KEPT_FOR.ago).limit(10_000).in_batches(of: 1000).delete_all
  end
end
