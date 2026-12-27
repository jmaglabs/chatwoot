# Voices of the Respostas em áudio of the AI agents (Agente de IA > Configuração). Administrators only.
#   GET  /crm/ai_voices?provider=elevenlabs   the voices of the service with the key of the account
#                                             (elevenlabs, inworld, deepgram or openrouter)
#                                             (a list that costs nothing; kept for a few minutes)
#   POST /crm/ai_voices/sample                { agent_id, voice_provider, voice_id, voice_speed }
#        reads a short sample aloud: a paid call, only when the administrator asks, recorded as
#        usage (voice_sample). Answers { ok, audio (base64), content_type } or { ok: false, error_code }.
class Api::V1::Accounts::Crm::AiVoicesController < Api::V1::Accounts::Crm::BaseController
  CACHE_TTL = 10.minutes

  requires_account_module :ai_agents

  before_action :fetch_provider

  def index
    authorize CrmAiAgent, :index?
    client = Crm::Ai::Voice.client(Current.account, @provider)
    return render(json: { voices: [], error_code: 'no_key' }) if client.nil?

    render json: { voices: cached_voices(client), error_code: nil }
  rescue Crm::Ai::Voice::Provider::Error => e
    render json: { voices: [], error_code: e.code }
  end

  def sample
    agent = CrmAiAgent.find_by!(account_id: Current.account.id, id: params[:agent_id])
    authorize agent, :update?
    voice = sample_voice
    return render(json: { ok: false, error_code: 'voice_invalid' }, status: :unprocessable_content) if voice.nil?

    result = Crm::Ai::Voice::Speaker.new(account: Current.account, agent: agent, feature: Crm::Ai::Voice::SAMPLE_FEATURE, voice: voice)
                                    .call(sample_text)
    return render(json: { ok: false, error_code: result.problem }) unless result.ok?

    render json: { ok: true, audio: Base64.strict_encode64(result.audio), content_type: result.content_type }
  end

  private

  def fetch_provider
    @provider = (params[:provider] || params[:voice_provider]).to_s
    raise ActiveRecord::RecordNotFound unless Crm::Ai::Voice::PROVIDER_IDS.include?(@provider)
  end

  # The list changes with the key: a new key reads it again.
  def cached_voices(client)
    key = Crm::Ai::Voice.key_in_use(Current.account, @provider)
    Rails.cache.fetch(['crm_ai_voices', Current.account.id, @provider, key&.id, key&.api_key_updated_at.to_i], expires_in: CACHE_TTL) do
      client.voices.map(&:to_h)
    end
  end

  def sample_voice
    voice_id = params[:voice_id].to_s.strip.presence
    speed = params[:voice_speed].presence&.to_d
    return if voice_id && !Crm::Ai::Voice::VOICE_ID_FORMAT.match?(voice_id)
    return if speed && !Crm::Ai::Voice::SPEEDS.cover?(speed)

    { provider: @provider, voice_id: voice_id, speed: speed }
  end

  def sample_text
    Crm::AiAgents.in_account_language(Current.account) { I18n.t('crm_ai_agents.voice.sample_text') }.first(Crm::Ai::Voice::SAMPLE_CHARS)
  end
end
