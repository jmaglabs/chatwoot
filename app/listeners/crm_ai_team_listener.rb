# "@IA" in a private note of a conversation: the AI answers in another private
# note, for the team only (Crm::AiTeam::ConversationNote).
# Every new message: the AI updates its memory of the contact (Crm::Ai::ContactMemoryReading).
# A resolved conversation: the AI checks if something was left to do (Crm::Ai::PendingAfterClose).
class CrmAiTeamListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return if message.nil?

    Crm::Ai::ContactMemoryReading.message_created!(message)
    Crm::AiTeam::ConversationNoteJob.perform_later(message.id) if Crm::AiTeam::ConversationNote.trigger?(message)
  end

  def conversation_resolved(event)
    conversation, = extract_conversation_and_account(event)
    Crm::Ai::PendingAfterClose.resolved!(conversation, event.timestamp)
  end
end
