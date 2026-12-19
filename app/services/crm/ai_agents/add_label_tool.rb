# Tool the model calls to add one of the account labels to this conversation.
# It only acknowledges; Crm::AiAgents::Actions checks that the label exists and
# adds it after the answer is accounted.
class Crm::AiAgents::AddLabelTool < RubyLLM::Tool
  description 'Add one of the labels listed under "Labels" to this conversation, when the conversation clearly fits it. ' \
              'Then keep answering the customer normally.'
  parameter :label, description: 'Name of the label, exactly as in the list'

  def self.tool_name
    'add_label'
  end

  def execute(label:)
    { status: 'accepted', label: label.to_s }
  end
end
