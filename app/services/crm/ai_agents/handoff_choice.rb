# Decides, without any AI call, what a handoff call of the AI really is.
#
# The conversation goes to people only when the customer asked for a person or
# the matter needs one (reason customer_asked or needs_person: a serious
# complaint, a request outside what the AI can do, a rule of its instructions).
# So do spam and another robot (possible_spam, possible_bot), with nothing else of
# that answer: no text, no case, no follow-up.
# Any other handoff is a doubt: what the customer asked is not in what the AI
# was given, or the AI is not sure of it. Unless the customer asked for a person
# in their last messages, a doubt:
# - becomes a support case when the agent has the case tool (open_case, or
#   add_to_case while a case is open), and the customer reads that the AI will
#   confirm and come back, with no word about people; the AI keeps the
#   conversation, as when it calls open_case itself;
# - without the case tool, still goes to the team, but with the reason
#   no_information, whose fixed text says the same and names nobody.
#
# Used by Crm::AiAgents::Responder, Crm::AiAgents::GuidedReply and
# Crm::AiAgents::TestRun, so the test screen shows what the customer would read.
class Crm::AiAgents::HandoffChoice
  PERSON_REASONS = %w[customer_asked needs_person].freeze
  CASE_TOOLS = %w[open_case add_to_case].freeze
  # Compared lowercased and without accents (Crm::AiAgents::PromiseCheck.normalize). A false
  # match only keeps the handoff, as before this check.
  PERSON_WORDS = %w[atendente atendentes humano humana operador operadora gerente supervisor supervisora human representative
                    operator manager asesor asesora].freeze
  PERSON_PHRASES = ['atendimento humano', 'ser humano', 'pessoa real', 'pessoa de verdade', 'alguem de verdade', 'alguem real',
                    'real person', 'live agent', 'persona real'].freeze
  # Words after "falar com o/a" that are not the name of someone of the team: the AI
  # itself, the customer's own ("a minha esposa", "o meu sócio") or a relative.
  NOT_A_NAME = %w[ia bot robo robozinho assistente inteligencia minha meu minhas meus nossa nosso
                  esposa marido mulher namorada namorado noiva noivo mae pai filha filho irma irmao familia vizinha vizinho].freeze
  ASKED_FOR_PERSON = [
    /\b(#{(PERSON_WORDS + PERSON_PHRASES).join('|')})\b/o,
    /\b(falar|conversar|tratar)\s+com\s+(alguem|uma pessoa|outra pessoa|o responsavel|a responsavel|um especialista|uma especialista)\b/,
    # "pode chamar alguém?", "me passa para uma pessoa"
    /\b(chamar|chama|chame|chamem|passar|passa|passe|transferir|transfere|transfira)\s+(me\s+)?(para\s+|pra\s+)?(alguem|uma pessoa|outra pessoa)\b/,
    # someone by name ("falar com a Maria"); the AI itself is not a person, and neither
    # is someone of the customer's own ("vou falar com a minha esposa e volto")
    /\b(falar|conversar|tratar)\s+com\s+(o|a)\s+(?!(#{NOT_A_NAME.join('|')})\b)[a-z]{3,}/o,
    /\b(talk|speak|chat)\s+(to|with)\s+(someone|somebody|a person|an agent|a specialist)\b/,
    /\b(get|call|bring)\s+(me\s+)?(someone|somebody|a person)\b/,
    /\bhablar\s+con\s+(alguien|una persona|un agente)\b/
  ].freeze

  def self.asked_for_person?(text)
    plain = Crm::AiAgents::PromiseCheck.normalize(text)
    ASKED_FOR_PERSON.any? { |pattern| plain.match?(pattern) }
  end

  # actions: Crm::AiAgents::Actions (or TestActions) of the agent for this answer.
  # customer_text: the last messages of the customer (Crm::AiAgents::Prompt.recent_customer_text).
  def initialize(agent:, actions:, customer_text:)
    @agent = agent
    @actions = actions
    @customer_text = customer_text.to_s
  end

  # The same result, or one in which the handoff call became a case (and the
  # text for the customer) or got the reason no_information.
  def apply(result)
    call = handoff_call(result)
    return result if call.nil? || person?(call)
    return rebuild(result, '', [call]) if silent?(call)

    doubt(result, call)
  end

  private

  def doubt(result, call)
    others = result.tool_calls.reject { |item| item.equal?(call) }
    return rebuild(result, checking_text, others) if others.any? { |item| CASE_TOOLS.include?(item[:name].to_s) }

    to_team = case_call(call[:arguments].to_h.stringify_keys)
    return rebuild(result, checking_text, others + [to_team]) if to_team

    rebuild(result, result.content, others + [no_information(call)])
  end

  def handoff_call(result)
    return unless result.ok?

    result.tool_calls.find { |item| item[:name].to_s == Crm::AiAgents::HandoffTool.tool_name }
  end

  def person?(call)
    PERSON_REASONS.include?(reason_of(call)) || (!silent?(call) && self.class.asked_for_person?(@customer_text))
  end

  def silent?(call)
    CrmAiHandoff::SILENT_REASONS.include?(reason_of(call))
  end

  def reason_of(call)
    call[:arguments].to_h.stringify_keys['reason'].to_s
  end

  def no_information(call)
    call.merge(arguments: call[:arguments].to_h.stringify_keys.merge('reason' => Crm::AiAgents::HandoffTool::NO_INFORMATION))
  end

  # The call that takes the doubt to the team, or nil when no case can take it.
  def case_call(arguments)
    question = arguments['question'].to_s.squish
    summary = arguments['summary'].to_s.strip
    case @actions.case_tool_for_question
    when Crm::AiAgents::CaseNoteTool.tool_name then note_call(question, summary)
    when Crm::AiAgents::OpenCaseTool.tool_name then open_call(question, summary)
    end
  end

  def note_call(question, summary)
    note = [question, summary].compact_blank.uniq.join("\n\n").presence || @customer_text.strip
    call(Crm::AiAgents::CaseNoteTool.tool_name, 'note' => note) if note.present?
  end

  def open_call(question, summary)
    title = question.presence || summary.squish.presence || @customer_text.squish
    details = summary.presence || question.presence || @customer_text.strip
    return if title.blank? || details.blank?

    call(Crm::AiAgents::OpenCaseTool.tool_name, 'title' => title, 'details' => details, 'question' => question)
  end

  def call(name, arguments)
    { id: "handoff_choice_#{name}", name: name, arguments: arguments }
  end

  def checking_text
    Crm::AiAgents.in_account_language(@agent.account) { I18n.t('crm_ai_agents.handoff.no_information') }
  end

  def rebuild(result, content, tool_calls)
    Crm::Ai::Result.success(content: content, tool_calls: tool_calls, usage: result.usage)
  end
end
