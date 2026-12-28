# Runs every minute (config/schedule.yml): starts the posts whose time came, and goes on with the ones whose own job was lost.
class Social::PublishDueJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_LIMIT = 50
  OVERDUE_AFTER = 1.minute

  def perform
    SocialPublication.due.order(:scheduled_at, :id).limit(BATCH_LIMIT).each { |publication| Social::Publishing::Start.new(publication).due }
    SocialPublicationTarget.overdue(OVERDUE_AFTER.ago).order(:next_attempt_at).limit(BATCH_LIMIT)
                           .each { |target| Social::PublishTargetJob.perform_later(target) }
    settle_the_rest
  end

  private

  # The network left (its inbox was deleted) while the post was on its way.
  def settle_the_rest
    running = SocialPublicationTarget.publishing.select(:publication_id)
    SocialPublication.publishing.where.not(id: running).limit(BATCH_LIMIT).each { |publication| Social::Publishing::Settle.new(publication).perform }
  end
end
