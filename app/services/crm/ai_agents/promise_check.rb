# Catches, without any AI call, an answer in which the AI tells the customer it
# is passing the conversation to a person, or ends promising to come back ("um
# momento", "vou verificar"), but called no tool that does it (handoff,
# open_case, add_to_case). Sent like that, the customer waits for someone who
# never comes. Crm::AiAgents::Responder (and Crm::AiAgents::GuidedReply) then
# pass the conversation to the team, sending that same text as the handoff message.
#
# The text is compared lowercased and without accents. A promise to pass to
# people counts anywhere; a promise to wait or to check counts only at the end
# of the answer (its last two sentences with words), so an answer that checks
# and then gives the information ("vou verificar: ...") is not caught.
module Crm::AiAgents::PromiseCheck
  # Tools that really take the matter to people.
  TOOLS = %w[handoff open_case add_to_case transfer_to_agent].freeze

  PEOPLE = '(atendente|atendimento humano|humano|pessoa|especialista|consultor|consultora|vendedor|vendedora|equipe|time|setor|' \
           'colega|responsavel|gerente|agent|human|person|someone|team|representative|specialist)'.freeze

  SOON = '(vou|vamos|irei|iremos|estou|estamos|vai|sera|seras)'.freeze
  PASS = '(conect|transfer|encaminh|direcion|repass|pass|cham|acion)'.freeze
  CHECK = '(verificar|checar|consultar|confirmar|conferir|ver isso|ver com|olhar|analisar|averiguar)'.freeze

  ANYWHERE = [
    # "vou te conectar / transferir / encaminhar com um atendente", "já estou passando para a equipe"
    /\b#{SOON}\b[^.!?\n]{0,25}?\b#{PASS}\w*[^.!?\n]{0,60}?\b#{PEOPLE}\w*/o,
    # "um atendente vai falar com você", "a equipe já vai te responder" (not "a equipe entra em contato em 2 dias")
    /\b#{PEOPLE}\w*[^.!?\n]{0,40}?\b(ja vai|vai|ira)\s+(ja\s+)?(te\s+|lhe\s+)?(falar com voce|falar contigo|responder|atender|continuar)/o,
    # English
    /\b(i'?ll|i will|let me|i am going to|i'm going to)\s+(now\s+)?(connect|transfer|pass|forward|put)\b[^.!?\n]{0,60}?\b#{PEOPLE}\w*/o
  ].freeze

  AT_THE_END = [
    # "Um momento.", "só um instante, por favor", "aguarde um minutinho": not "leva um minuto".
    /(^|[,.!?:]\s*|\b(so|apenas|aguarde|espere|por favor)\s+)(um|uma)\s+(momento|momentinho|instante|minutinho)\b\s*([,.!?]|por favor|$)/,
    /\baguarde\s+(so\s+|apenas\s+)?(um|uma|enquanto|alguns|que eu|so)\b/,
    /\b(vou|vamos|irei|deixa eu|deixe eu|deixe-me|deixa-me|ja vou)\s+#{CHECK}\b(?!\s*:)/o,
    /\b(ja\s+)?(te|lhe)\s+(retorno|aviso|respondo|chamo)\b/,
    /\b(retorno|volto)\s+(em breve|logo|ja|com a resposta|com mais)\b/,
    /\b(one moment|just a moment|a moment please|please hold|hold on|let me check|i'?ll check|i will check|i'?ll get back)\b/
  ].freeze

  module_function

  # tool_calls: what the model called in the same answer ([{ name: }]).
  def promised?(text, tool_calls = [])
    return false if text.blank?
    return false if Array(tool_calls).any? { |call| TOOLS.include?(call[:name].to_s) }

    plain = normalize(text)
    return true if ANYWHERE.any? { |pattern| plain.match?(pattern) }

    ending = plain.split(/(?<=[.!?\n])\s+/).grep(/[a-z]/).last(2).join(' ')
    AT_THE_END.any? { |pattern| ending.match?(pattern) }
  end

  # The note for the team when the check passed the conversation on.
  def summary(account)
    Crm::AiAgents.in_account_language(account) { I18n.t('crm_ai_agents.handoff.promised_summary') }
  end

  def normalize(text)
    I18n.transliterate(text.to_s.unicode_normalize(:nfc).tr('…', '.')).downcase.squish
  end
end
