# "@IA" in a private note of a conversation: the AI answers in another private
# note, for the team only (Crm::AiTeam::ConversationNote).
# A resolved conversation: the AI checks if something was left to do (Crm::Ai::PendingAfterClose).
class CrmAiTeamListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless message && Crm::AiTeam::ConversationNote.trigger?(message)

    Crm::AiTeam::ConversationNoteJob.perform_later(message.id)
  end

  def conversation_resolved(event)
    conversation, = extract_conversation_and_account(event)
    Crm::Ai::PendingAfterClose.resolved!(conversation, event.timestamp)
  end
end
