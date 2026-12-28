class Instagram::ReadCommentsJob < ApplicationJob
  queue_as :low

  def perform(post)
    Instagram::Comments::Reader.new(inbox: post.inbox).comments(post)
    InstagramComment.broadcast(post.inbox, post.id)
  rescue Instagram::GraphClient::Error => e
    # The page reads it again when somebody opens it.
    Rails.logger.info("[Instagram] comments of post #{post.id} not read: #{e.kind}")
  end
end
