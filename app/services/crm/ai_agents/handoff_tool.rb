# Tool the model calls to pass the conversation to a human. It only
# acknowledges; Crm::AiAgents::Responder reads the call from the result and
# records the handoff, so nothing changes before the call is accounted.
class Crm::AiAgents::HandoffTool < RubyLLM::Tool
  REASONS = %w[requested_by_ai customer_asked].freeze
  # Kept as requested_by_ai; it only changes what the customer is told.
  NO_INFORMATION = 'no_information'.freeze
  # A tool of another system did not answer (Crm::AiTools::Toolbox).
  TOOL_FAILED = 'tool_failed'.freeze
  # Reasons with a text of their own when the agent has none.
  OWN_TEXTS = [NO_INFORMATION, TOOL_FAILED].freeze

  description 'Pass this conversation to a human agent. Use it when the customer asks for a person, ' \
              'when the information is not in what you were given and you cannot open a support case, or when the matter ' \
              'needs a person to take over. After calling it, stop answering.'
  parameter :reason, description: 'customer_asked when the customer asked for a person; no_information when the answer is not in ' \
                                  'what you were given; otherwise requested_by_ai'
  parameter :summary, description: 'Short summary for the human agent: who the customer is, what they need, what was tried'
  parameter :question, description: 'The customer question or need that you could not answer, in one short sentence of up to ' \
                                    '140 characters, in the language of the conversation (e.g. "What are the benefits of membership?"). ' \
                                    'No names, phones, e-mails or other personal data'

  def self.tool_name
    'handoff'
  end

  def self.normalize_reason(value)
    REASONS.include?(value.to_s) ? value.to_s : 'requested_by_ai'
  end

  # What the customer is told: the text of the agent. Without one, only who asked
  # something the AI does not know, or could not look up, gets a word, so the question is not left in the air.
  def self.customer_message(agent, reason)
    return agent.handoff_message if agent.handoff_message.present? || OWN_TEXTS.exclude?(reason.to_s)

    locale = agent.account.locale.to_s
    I18n.with_locale(I18n.locale_available?(locale) ? locale : I18n.default_locale) { I18n.t("crm_ai_agents.handoff.#{reason}") }
  end

  def execute(reason:, summary:, question: nil)
    { status: 'handed_off', reason: self.class.normalize_reason(reason), summary_received: summary.to_s.present?,
      question_received: question.to_s.present? }
  end
end
