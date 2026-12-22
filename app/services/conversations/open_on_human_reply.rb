# A person of the team answered a pending conversation (with the bot or the AI):
# it becomes open (request of 21/12/2026). Called by
# Message#mark_pending_conversation_as_open_for_human_response.
#
# Who has it does not change. The Atendimento keeps the conversations a person
# answered with that person through the pause of the AI (CrmAiHandoff
# acknowledged_by), unassigned, so it comes back to the queue when the customer
# writes again; assigning it here would hide it there. And the automatic
# assignment of the inbox does not run for this opening either: it would give to
# someone else a conversation that a person just answered. "Assumir" still
# assigns it (Crm::AttendanceHandover#take!).
class Conversations::OpenOnHumanReply
  def initialize(conversation)
    @conversation = conversation
  end

  def perform
    @conversation.skip_auto_assignment = true
    @conversation.open!
  ensure
    @conversation.skip_auto_assignment = nil
  end
end
