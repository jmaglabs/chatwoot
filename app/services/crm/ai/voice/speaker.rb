# Reads a text aloud with a voice of the account (Respostas em áudio):
#
#   result = Crm::Ai::Voice::Speaker.new(account: account, agent: agent, conversation: conversation).call(text)
#   result.ok? ? [result.audio, result.content_type] : result.problem
#
# The same checks and the same usage row of every AI call (Crm::Ai::Client):
# AI on, budget left and a key of the voice service. The provider column of the
# row is the voice service, the input tokens are the characters read. An error
# of the service costs nothing. voice: { provider:, voice_id:, speed: } replaces
# the choice of the agent (the sample of the screen, before saving).
class Crm::Ai::Voice::Speaker < Crm::Ai::Client
  def initialize(account:, agent:, conversation: nil, feature: Crm::Ai::Voice::FEATURE, voice: nil)
    super(account: account, feature: feature, source: agent, conversation: conversation, agent: agent)
    voice ||= { provider: agent.voice_provider, voice_id: agent.voice_id, speed: agent.voice_speed }
    @voice_provider = voice[:provider].to_s.presence
    @voice_id = voice[:voice_id].to_s.presence || Crm::Ai::Voice.default_voice(@voice_provider)
    @speed = voice[:speed].presence&.to_d || 1
  end

  def call(text)
    @characters = text.to_s.length
    @charged = 0
    reason, reservation = reserve(estimated_cost)
    return blocked(reason) if reason

    speak(text.to_s, reservation)
  end

  # Without a key of the voice service, the call is blocked as any AI without a key.
  def blocked_reason(estimated_cents = 0)
    reason_with(voice_client.present?, estimated_cents)
  end

  private

  def speak(text, reservation)
    started = monotonic_now
    raise Crm::Ai::Voice::Provider::Error, 'bad_answer' if @voice_id.blank?

    audio = voice_client.speak(text, voice: @voice_id, speed: @speed)
    content_type = Crm::Ai::Voice.content_type_of(audio)
    raise Crm::Ai::Voice::Provider::Error, 'audio_format' if content_type.nil?

    @charged = @characters
    usage = record_usage('ok', latency_ms: elapsed_ms(started), reservation: reservation)
    Crm::Ai::Voice::Speech.new(status: :ok, usage: usage, audio: audio, content_type: content_type)
  rescue Crm::Ai::Voice::Provider::Error => e
    Rails.logger.warn("CRM AI #{feature} call failed for account #{account.id}: #{@voice_provider} #{e.code}")
    usage = record_usage('error', error_code: "voice_#{e.code}", latency_ms: elapsed_ms(started), reservation: reservation)
    Crm::Ai::Result.failure(usage.error_code, usage: usage)
  rescue StandardError
    release(reservation)
    raise
  end

  def voice_client
    return @voice_client if defined?(@voice_client)

    @voice_client = @voice_provider && Crm::Ai::Voice.client(account, @voice_provider)
  end

  def voice_model
    Crm::Ai::Voice.provider_class(@voice_provider)&.model
  end

  def usage_identity
    { account: account, feature: feature, source_type: source_type, source_id: source_id, conversation_id: @conversation&.id,
      provider: (@voice_provider if voice_model), model: voice_model, background_run_id: CrmAiBackgroundRun.current_id }
  end

  def estimated_cost
    return 0 unless settings.enabled? && voice_client

    Crm::Ai::Pricing.voice_cost_cents(model: voice_model, characters: @characters)
  end

  def token_counts(_llm, _response)
    [@charged.to_i, 0]
  end

  def cost_of(model, characters, _output)
    Crm::Ai::Pricing.voice_cost_cents(model: model, characters: characters)
  end
end
