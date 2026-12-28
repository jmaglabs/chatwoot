# Tool the model calls to pass the conversation to a human. It only
# acknowledges; Crm::AiAgents::Responder reads the call from the result and
# records the handoff, so nothing changes before the call is accounted.
class Crm::AiAgents::HandoffTool < RubyLLM::Tool
  REASONS = ['requested_by_ai', 'customer_asked', *CrmAiHandoff::SILENT_REASONS].freeze
  # Kept as requested_by_ai; it only changes what the customer is told.
  NO_INFORMATION = 'no_information'.freeze
  # A tool of another system did not answer (Crm::AiTools::Toolbox).
  TOOL_FAILED = 'tool_failed'.freeze
  # Reasons with a text of their own when the agent has none.
  OWN_TEXTS = [NO_INFORMATION, TOOL_FAILED].freeze

  description 'Pass this conversation to a person. Use it only when the customer asks for a person (an attendant, a human), ' \
              'for a serious complaint, for a request outside what you can do, when your instructions say to pass the ' \
              'conversation to a person, or when who writes is spam or another robot (possible_spam, possible_bot). Not knowing ' \
              'or not being sure of an answer is not a reason: open a support case when you have that tool, otherwise use the ' \
              'reason no_information. After calling it, stop answering.'
  parameter :reason, description: 'customer_asked when the customer asked for a person; needs_person for a serious complaint, a ' \
                                  'request outside what you can do or a rule of your instructions; no_information when the ' \
                                  'answer is not in what you were given; possible_spam for advertising, a scam or a chain ' \
                                  'message; possible_bot when another automatic system answers you, not a person'
  parameter :summary, description: 'Short summary for the human agent: who the customer is, what they need, what was tried. For ' \
                                   'possible_spam and possible_bot: what led you to this'
  parameter :question, description: 'The customer question or need that you could not answer, in one short sentence of up to ' \
                                    '140 characters, in the language of the conversation (e.g. "What are the benefits of membership?"). ' \
                                    'No names, phones, e-mails or other personal data'

  def self.tool_name
    'handoff'
  end

  def self.normalize_reason(value)
    REASONS.include?(value.to_s) ? value.to_s : 'requested_by_ai'
  end

  # What the customer is told. For what the AI does not know, always the fixed text that it will confirm and come
  # back, never the text of the agent, which may promise a person (Crm::AiAgents::HandoffChoice). Otherwise the
  # text of the agent; without one, only who could not be looked up for gets a word, so the question is not left in the air.
  # Spam and other robots are told nothing.
  def self.customer_message(agent, reason)
    return if CrmAiHandoff::SILENT_REASONS.include?(reason.to_s)
    return agent.handoff_message if reason.to_s != NO_INFORMATION && (agent.handoff_message.present? || OWN_TEXTS.exclude?(reason.to_s))

    Crm::AiAgents.in_account_language(agent.account) { I18n.t("crm_ai_agents.handoff.#{reason}") }
  end

  def execute(reason:, summary:, question: nil)
    { status: 'handed_off', reason: self.class.normalize_reason(reason), summary_received: summary.to_s.present?,
      question_received: question.to_s.present? }
  end
end
