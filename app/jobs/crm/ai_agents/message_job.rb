# Answers one customer message with the inbox AI agent (enqueued with a short
# delay so a burst of messages gets one reply to the last of them).
class Crm::AiAgents::MessageJob < ApplicationJob
  DEBOUNCE = 5.seconds

  # A chatbot calls the AI inside the transaction that ends its part.
  self.enqueue_after_transaction_commit = true

  queue_as :default

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil?

    Crm::AiAgents::Responder.new(message).perform
    # A conversation already passed to the team gets no answer, only word that it was.
    Crm::AiAgents::StillWaiting.new(message).perform
  end
end
