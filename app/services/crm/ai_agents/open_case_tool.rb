# Tool the model calls to open a support case for the team. It only
# acknowledges; Crm::AiAgents::Actions opens the case after the answer is
# accounted (at most one open case per conversation).
#
# Besides problems, it covers what the AI must check with the team before
# answering ("vou confirmar com a equipe"): the AI never promises to check and
# come back without a case, so the team always gets the question.
class Crm::AiAgents::OpenCaseTool < RubyLLM::Tool
  description 'Open a support case for the team, in the same turn, when people must act or answer: the customer reports a ' \
              'problem that needs follow-up (a defect, a complaint, a refund, a delivery issue), or asks something you do not ' \
              'know or must confirm with the team before answering (a price, stock, a deadline, an exception, the status of ' \
              'an order). Call it every time you would tell the customer that you will check, confirm or ask the team and come ' \
              'back. Then keep answering the customer normally.'
  parameter :title, description: 'Short title of the problem or question, up to 160 characters'
  parameter :details, description: 'What the customer needs or what happened, with the facts the customer gave, and what the team must answer'

  def self.tool_name
    'open_case'
  end

  def execute(title:, details:)
    { status: 'accepted', title_received: title.to_s.present?, details_received: details.to_s.present? }
  end
end
