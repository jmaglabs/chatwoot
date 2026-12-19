# The customer picked an option of a menu on the website chat.
class Crm::Chatbots::ChoiceJob < ApplicationJob
  self.enqueue_after_transaction_commit = true

  queue_as :medium

  retry_on StandardError, wait: 10.seconds, attempts: 3

  def perform(run_id, outbound_id, title)
    run = CrmChatbotRun.active.find_by(id: run_id)
    Crm::Chatbots::Runner.new(run).choose!(outbound_id, title) if run
  end
end
