# "@IA" in a private note of a conversation: the AI answers in another private
# note, for the team only (Crm::AiTeam::ConversationNote).
class CrmAiTeamListener < BaseListener
  def message_created(event)
    message = event.data[:message]
    return unless message && Crm::AiTeam::ConversationNote.trigger?(message)

    Crm::AiTeam::ConversationNoteJob.perform_later(message.id)
  end
end
