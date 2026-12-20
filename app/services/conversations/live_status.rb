# Live state of a conversation for the people of the team (dashboard only, never
# the contact): who has it open (Conversations::ViewerTracker) and what the AI
# agent is doing in it (Crm::AiAgents::Activity). Sent straight over ActionCable
# to the inbox members and the administrators, the same people that get its
# typing events.
module Conversations::LiveStatus
  module_function

  def tokens(conversation)
    (conversation.inbox.members.pluck(:pubsub_token) + conversation.account.administrators.pluck(:pubsub_token)).compact.uniq
  end

  # A failure here must never break whoever calls it (an AI turn, a cable action).
  def broadcast(tokens, event, data)
    Array(tokens).each { |token| ActionCable.server.broadcast(token, { event: event, data: data }) }
  rescue StandardError => e
    Rails.logger.warn("[LiveStatus] #{event} not sent: #{e.class}")
  end
end
