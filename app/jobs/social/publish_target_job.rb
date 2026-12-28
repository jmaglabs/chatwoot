# One step of a post on its way to one network (Social::Publishing::Runner). Safe to run more than once.
class Social::PublishTargetJob < ApplicationJob
  self.enqueue_after_transaction_commit = true

  queue_as :medium
  discard_on ActiveJob::DeserializationError

  def perform(target)
    Social::Publishing::Runner.new(target).perform
  end
end
