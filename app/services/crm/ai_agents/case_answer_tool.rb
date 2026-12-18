# Tool the model calls when the customer gave what the team had asked for in a
# case. It only acknowledges; Crm::AiAgents::Actions gives the answer to the
# case after the reply is accounted.
class Crm::AiAgents::CaseAnswerTool < RubyLLM::Tool
  description 'Give the team the information it asked the customer for, as soon as the customer sent it. ' \
              'Then tell the customer the team will go on from here.'
  parameter :case_id, description: 'Id of the case waiting for the customer, from the instructions'
  parameter :answer, description: 'What the customer answered, with every fact they gave'

  def self.tool_name
    'provide_case_answer'
  end

  def execute(case_id:, answer:)
    { status: 'accepted', case_id: case_id.to_s, answer_received: answer.to_s.present? }
  end
end
