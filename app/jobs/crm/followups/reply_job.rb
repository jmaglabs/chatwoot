# A customer message reached a conversation with an active follow-up run:
# classify it (when the run waits for a reply) or stop the run (stop on reply).
class Crm::Followups::ReplyJob < ApplicationJob
  queue_as :medium

  retry_on StandardError, wait: 30.seconds, attempts: 3 do |job, error|
    Crm::Followups::Jobs.give_up(job.arguments.first, error)
  end

  def perform(run_id, message_id)
    run = CrmFollowupRun.find_by(id: run_id)
    return if run.nil? || !run.active?

    message = Message.find_by(id: message_id, conversation_id: run.conversation_id)
    return if message.nil?

    # Module off: the reply still stops or answers the run, but nothing is sent
    # and no AI is called until the module is back on.
    paused = !AccountModules.enabled?(run.account, 'crm_followups')
    Crm::Followups::Runner.new(run).handle_reply!(message, use_ai: executions == 1, paused: paused)
  end
end
