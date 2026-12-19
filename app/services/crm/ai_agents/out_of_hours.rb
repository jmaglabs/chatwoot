# A customer wrote while the AI agent is closed (CrmAiAgent#schedule): the
# message is answered at the next opening, by the agent in charge then.
#
# The out_of_hours_message goes once per closed period and conversation, unless
# the inbox already sent its own out of office message in that period. It is not
# an answer (no reply limit, the message still waits for its answer) and it is
# dropped when a person takes the conversation before it goes out.
class Crm::AiAgents::OutOfHours
  # A little after the opening, so the answer never runs while still closed.
  MARGIN = 5.seconds

  def initialize(agent:, conversation:, message:, run:)
    @agent = agent
    @conversation = conversation
    @message = message
    @run = run
    @hours = agent.hours
  end

  # Leaves in the run that it was closed, and whether the notice went.
  def perform
    opening = @hours.next_opening
    Crm::AiAgents::MessageJob.set(wait_until: opening + MARGIN).perform_later(@message.id) if opening
    @run.out_of_hours(@agent, notify)
    @run.not_used('out_of_hours')
  end

  private

  def notify
    text = @agent.out_of_hours_message.to_s.strip
    return false if text.blank? || told?(@hours.closed_since)

    Crm::Outbound.enqueue(conversation: @conversation, content: text, source_type: Crm::AiAgents::CLOSED_SOURCE,
                          source_id: @message.id, sender: @agent.agent_bot)
    true
  end

  def told?(since)
    CrmOutboundMessage.exists?(['conversation_id = ? AND source_type = ? AND created_at >= ?', @conversation.id,
                                Crm::AiAgents::CLOSED_SOURCE, since]) || inbox_told?(since)
  end

  # The out of office message of the inbox (Chatwoot working hours).
  def inbox_told?(since)
    text = @conversation.inbox.out_of_office_message
    text.present? && @conversation.messages.where(message_type: :template, content: text).exists?(['created_at >= ?', since])
  end
end
