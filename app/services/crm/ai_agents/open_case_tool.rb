# Tool the model calls to open a support case for the team. It only
# acknowledges; Crm::AiAgents::Actions opens the case after the answer is
# accounted (at most one open case per conversation).
class Crm::AiAgents::OpenCaseTool < RubyLLM::Tool
  description 'Open a support case for the team when the customer reports a problem that needs follow-up by people ' \
              '(a defect, a complaint, a refund, a delivery issue). Then keep answering the customer normally.'
  parameter :title, description: 'Short title of the problem, up to 160 characters'
  parameter :details, description: 'What happened, with the facts the customer gave'

  def self.tool_name
    'open_case'
  end

  def execute(title:, details:)
    { status: 'accepted', title_received: title.to_s.present?, details_received: details.to_s.present? }
  end
end
