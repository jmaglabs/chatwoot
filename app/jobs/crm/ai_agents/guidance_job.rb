# The AI goes on with a conversation a person gave back with guidance
# (Crm::AiAgents::Guidance), without waiting for the customer to write again.
class Crm::AiAgents::GuidanceJob < ApplicationJob
  # The note is written inside the request that gives the conversation back.
  self.enqueue_after_transaction_commit = true

  queue_as :default

  def perform(note_id)
    note = Message.find_by(id: note_id)
    return if note.nil? || !note.private? || !note.source_id.to_s.start_with?(Crm::AiAgents::Guidance::NOTE_SOURCE_PREFIX)

    Crm::AiAgents::GuidedReply.new(note).perform
  end
end
