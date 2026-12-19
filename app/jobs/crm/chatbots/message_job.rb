# Takes a customer message to the chatbot. Waits a moment so that a burst of
# messages is read together, by the job of the last one.
class Crm::Chatbots::MessageJob < ApplicationJob
  DEBOUNCE = 2.seconds

  self.enqueue_after_transaction_commit = true

  queue_as :medium

  retry_on StandardError, wait: 10.seconds, attempts: 3 do |job, error|
    ChatwootExceptionTracker.new(error).capture_exception
    run = Crm::Chatbots.run_for(Message.find(job.arguments.first).conversation)
    Crm::Chatbots::Runner.new(run).fail!('error') if run
  end

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil? || newer?(message)

    Crm::Chatbots::Inbound.new(message).perform
  end

  private

  def newer?(message)
    message.conversation.messages.incoming.exists?(private: false, id: (message.id + 1)..)
  end
end
