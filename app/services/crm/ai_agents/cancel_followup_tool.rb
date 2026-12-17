# Tool the model calls to stop a follow-up running on this conversation. It
# only acknowledges; Crm::AiAgents::Actions cancels the run after the answer is
# accounted.
class Crm::AiAgents::CancelFollowupTool < RubyLLM::Tool
  description 'Stop a follow-up marked as running under "Follow-ups", when it no longer makes sense ' \
              '(for example the customer already bought or asked not to be contacted). Then keep answering normally.'
  parameter :flow_id, description: 'Id of the running follow-up, from the list in the instructions'

  def self.tool_name
    'cancel_followup'
  end

  def execute(flow_id:)
    { status: 'accepted', flow_id: flow_id.to_s }
  end
end
