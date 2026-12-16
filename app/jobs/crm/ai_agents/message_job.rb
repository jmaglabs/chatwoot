# Answers one customer message with the inbox AI agent (enqueued with a short
# delay so a burst of messages gets one reply to the last of them).
class Crm::AiAgents::MessageJob < ApplicationJob
  DEBOUNCE = 5.seconds

  queue_as :default

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil?

    Crm::AiAgents::Responder.new(message).perform
  end
end
