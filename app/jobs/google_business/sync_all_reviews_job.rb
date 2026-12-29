# Every 15 minutes (config/schedule.yml): reads the reviews of each account that
# chose a Google Business profile. A refused login waits for somebody to connect again.
class GoogleBusiness::SyncAllReviewsJob < ApplicationJob
  queue_as :low

  SPREAD = 5.seconds

  def perform
    ids = GoogleBusinessConnection.where(token_status: 'ok', account_id: Account.active.select(:id))
                                  .where(id: GoogleBusinessProfile.select(:google_business_connection_id)).order(:id).pluck(:id)
    ids.each_with_index { |id, index| GoogleBusiness::SyncReviewsJob.set(wait: index * SPREAD).perform_later(id) }
  end
end
