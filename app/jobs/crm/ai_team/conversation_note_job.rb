# Answers an "@IA" private note of a conversation (Crm::AiTeam::ConversationNote).
class Crm::AiTeam::ConversationNoteJob < ApplicationJob
  queue_as :medium

  def perform(message_id)
    message = Message.find_by(id: message_id)
    return if message.nil? || !Crm::AiTeam::ConversationNote.trigger?(message)

    Crm::AiTeam::ConversationNote.new(message).perform
  end
end
