class Internal::PruneCrmAdLinkClicksJob < ApplicationJob
  queue_as :scheduled_jobs

  def perform
    CrmAdLinkClick.where(created_at: ...CrmAdLinkClick::VALID_FOR.ago).limit(10_000).in_batches(of: 1000).delete_all
  end
end
