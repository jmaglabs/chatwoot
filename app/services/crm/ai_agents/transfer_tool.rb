# Tool the model calls to pass the conversation to another AI agent (for
# example from a triage agent to a finance specialist). It only acknowledges;
# Crm::AiAgents::Responder reads the call, checks that the target is one of
# the agent's routes and lets the target answer the same customer message.
class Crm::AiAgents::TransferTool < RubyLLM::Tool
  description 'Pass this conversation to another AI agent listed under "Agents you can pass to", ' \
              'when the customer need matches that agent better than you. After calling it, stop answering.'
  parameter :agent_id, description: 'Id of the agent that should take the conversation, from the list in the instructions'
  parameter :summary, description: 'Short summary for the next agent: what the customer needs and what was said'

  def self.tool_name
    'transfer_to_agent'
  end

  def execute(agent_id:, summary:)
    { status: 'transferred', agent_id: agent_id.to_s, summary_received: summary.to_s.present? }
  end
end
