# Tool the model calls when the customer asks or tells something new while a
# case is open in the conversation. It only acknowledges; Crm::AiAgents::Actions
# writes it in the case (Crm::SupportCases.customer_added!) after the answer is
# accounted, and the case goes back to the team.
class Crm::AiAgents::CaseNoteTool < RubyLLM::Tool
  description 'Write in the open case a new request or new facts the customer gave while the team works on the case, so ' \
              'the team sees them. Then tell the customer that you passed it to the team, without a deadline.'
  parameter :note, description: 'What the customer asked or told now, with every fact they gave'

  def self.tool_name
    'add_to_case'
  end

  def execute(note:)
    { status: 'accepted', note_received: note.to_s.present? }
  end
end
