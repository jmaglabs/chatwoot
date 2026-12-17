# Tool the model calls to move the conversation card to another funnel stage.
# It only acknowledges; Crm::AiAgents::Actions checks the stage and moves the
# card after the answer is accounted.
class Crm::AiAgents::MoveCardTool < RubyLLM::Tool
  description 'Move the card of this conversation to one of the stages listed under "Funnel stages". ' \
              'Use it when the conversation clearly reached that stage. Then keep answering the customer normally.'
  parameter :stage_id, description: 'Id of the stage, from the list in the instructions'

  def self.tool_name
    'move_card'
  end

  def execute(stage_id:)
    { status: 'accepted', stage_id: stage_id.to_s }
  end
end
