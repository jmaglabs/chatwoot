# An AI agent was turned off: drops its answers still waiting in the queue,
# asks another agent of the same conversation to answer instead and, where no
# agent is left, gives the waiting conversations to the team.
class Crm::AiAgents::TurnedOffJob < ApplicationJob
  queue_as :medium

  def perform(agent)
    return if agent.enabled?

    rows = waiting_answers(agent)
    message_ids = rows.pluck(:source_id).uniq
    rows.update_all(status: CrmOutboundMessage.statuses[:cancelled], updated_at: Time.current) # rubocop:disable Rails/SkipsModelValidations
    # Does nothing when part of the answer already went out or nobody else answers there.
    message_ids.each { |id| Crm::AiAgents::MessageJob.perform_later(id) }

    agent.answering_inboxes.each(&:release_bot_conversations_later)
  end

  private

  def waiting_answers(agent)
    CrmOutboundMessage.queued.where(account_id: agent.account_id, source_type: Crm::AiAgents::OUTBOUND_SOURCE, sender: agent.agent_bot)
  end
end
