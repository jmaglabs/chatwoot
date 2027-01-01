# Conversa por voz with the Agente geral (Crm::AiTeam::VoiceTalk), for who may
# talk to it in the Central de IA.
#
#   GET  /crm/ai_voice_talk             -> what is needed before talking, with the prices
#   POST /crm/ai_voice_talk/transcribe  { audio: file } -> { text } (a paid call)
#   POST /crm/ai_voice_talk/speak       { message_id:, agent_id: } -> { audio (base64), content_type }
#                                       one answer of the person's own chat, in a paid voice
# A blocked or failed call answers 422 with error_code.
class Api::V1::Accounts::Crm::AiVoiceTalksController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  before_action :authorize_talk

  def show
    render json: talk.options
  end

  def transcribe
    file = params[:audio]
    return failure('audio_unreadable') unless file.respond_to?(:read)
    return failure('audio_too_big') if file.size > Crm::AiTeam::VoiceTalk::MAX_BYTES

    outcome = talk.transcribe(file.read)
    return failure(outcome[:error_code]) if outcome[:error_code]

    render json: outcome
  end

  def speak
    speech = talk.speak(answer.content, params[:agent_id])
    return failure('voice_invalid') if speech.nil?
    return failure(speech.problem) unless speech.ok?

    render json: { audio: Base64.strict_encode64(speech.audio), content_type: speech.content_type }
  end

  private

  # The Central de IA, with the Agente geral switched on and allowed to this person.
  def authorize_talk
    authorize CrmAiTeamAgent, :index?
    kind = Crm::AiTeam::VoiceTalk::AGENT_KIND
    return if CrmAiTeamAgent.for(Current.account, kind).switched_on? && Crm::AiTeam::Catalog.allowed?(Current.account_user, kind)

    head :forbidden
  end

  def talk
    @talk ||= Crm::AiTeam::VoiceTalk.new(Current.account)
  end

  def answer
    CrmAiTeamMessage.where(role: 'assistant', thread_id: CrmAiTeamThread.of(Current.account, current_user).select(:id))
                    .find(params[:message_id])
  end

  def failure(code)
    render json: { error_code: code }, status: :unprocessable_content
  end
end
