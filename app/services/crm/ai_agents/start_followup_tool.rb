# Tool the model calls to start one of the account follow-ups on this
# conversation. It only acknowledges; Crm::AiAgents::Actions checks that the
# follow-up is on and starts it after the answer is accounted.
class Crm::AiAgents::StartFollowupTool < RubyLLM::Tool
  description 'Start one of the follow-ups listed under "Follow-ups" on this conversation, ' \
              'when its description fits the situation. Then keep answering the customer normally.'
  parameter :flow_id, description: 'Id of the follow-up, from the list in the instructions'

  def self.tool_name
    'start_followup'
  end

  def execute(flow_id:)
    { status: 'accepted', flow_id: flow_id.to_s }
  end
end
