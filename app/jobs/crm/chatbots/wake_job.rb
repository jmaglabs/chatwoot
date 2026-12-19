# A pause, or the time to answer, is over. Safe to run more than once.
class Crm::Chatbots::WakeJob < ApplicationJob
  self.enqueue_after_transaction_commit = true

  queue_as :medium

  retry_on StandardError, wait: 10.seconds, attempts: 3 do |job, error|
    ChatwootExceptionTracker.new(error).capture_exception
    run = CrmChatbotRun.active.find_by(id: job.arguments.first)
    Crm::Chatbots::Runner.new(run).fail!('error') if run
  end

  def perform(run_id)
    run = CrmChatbotRun.active.find_by(id: run_id)
    return if run.nil? || !AccountModules.enabled?(run.account, 'chatbots')

    Crm::Chatbots::Runner.new(run).wake!
  end
end
