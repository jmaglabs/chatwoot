# The AI was just blocked for a contact (CrmContactAiBlock): its conversations
# that waited for the AI (pending, nobody assigned, and no chatbot or external
# bot answers there) open for the team, so they show in the queue of
# Atendimento. No CrmAiHandoff and no bot handoff event: nothing counts as passed
# on by the AI. AI answers still in the queue are dropped when they come to go
# out (Crm::AiAgents.delivery_skip_reason).
class Crm::AiAgents::ContactAiBlockRelease
  def initialize(contact)
    @contact = contact
  end

  def perform
    @contact.conversations.pending.where(assignee_id: nil).includes(:inbox).find_each { |conversation| release(conversation) }
  end

  private

  def release(conversation)
    return if conversation.inbox.bot_answers?(@contact)

    conversation.with_lock do
      conversation.bot_handoff!(dispatch_event: false) if conversation.assignee_id.nil?
    end
  rescue ActiveRecord::RecordInvalid => e
    # One conversation with old invalid data must not hold back the others.
    ChatwootExceptionTracker.new(e, account: conversation.account).capture_exception
  end
end
