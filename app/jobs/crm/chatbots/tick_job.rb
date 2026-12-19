# Every minute: wakes the chatbots whose pause or answer time is over, each one
# in its own job.
class Crm::Chatbots::TickJob < ApplicationJob
  queue_as :scheduled_jobs

  BATCH_SIZE = 500

  def perform
    # With the Chatbot module off they wait until it is back on.
    runs = CrmChatbotRun.due.where(account_id: Account.feature_chatbots.select(:id))
    runs.order(:wake_at, :id).limit(BATCH_SIZE).pluck(:id).each { |run_id| Crm::Chatbots::WakeJob.perform_later(run_id) }
  end
end
