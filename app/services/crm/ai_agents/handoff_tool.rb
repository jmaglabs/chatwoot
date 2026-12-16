# Tool the model calls to pass the conversation to a human. It only
# acknowledges; Crm::AiAgents::Responder reads the call from the result and
# records the handoff, so nothing changes before the call is accounted.
class Crm::AiAgents::HandoffTool < RubyLLM::Tool
  REASONS = %w[requested_by_ai customer_asked].freeze

  description 'Pass this conversation to a human agent. Use it when the customer asks for a person, ' \
              'when you cannot help with the knowledge you have, or when the matter needs a human decision. ' \
              'After calling it, stop answering.'
  parameter :reason, description: 'customer_asked when the customer asked for a person; otherwise requested_by_ai'
  parameter :summary, description: 'Short summary for the human agent: who the customer is, what they need, what was tried'

  def self.tool_name
    'handoff'
  end

  def self.normalize_reason(value)
    REASONS.include?(value.to_s) ? value.to_s : 'requested_by_ai'
  end

  def execute(reason:, summary:)
    { status: 'handed_off', reason: self.class.normalize_reason(reason), summary_received: summary.to_s.present? }
  end
end
