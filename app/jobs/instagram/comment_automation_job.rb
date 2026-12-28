# Answers a comment that just came (Instagram::Comments::AutomationService).
class Instagram::CommentAutomationJob < ApplicationJob
  queue_as :default

  def perform(comment)
    try_again_at = Instagram::Comments::AutomationService.new(comment: comment).perform
    self.class.set(wait_until: try_again_at).perform_later(comment) if try_again_at
  end
end
