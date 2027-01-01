# Conversa por voz with the Agente geral (Central de IA). The browser records one
# turn, #transcribe turns it into text with the main AI of the account (a paid
# call) and the screen sends the text to the Central like a typed question. The
# answer is read by the voice of the browser; a paid voice service only when the
# person picks one, with the voice already chosen on an AI agent of the account
# (Respostas em áudio). Both paid calls are recorded as 'voice_talk'.
class Crm::AiTeam::VoiceTalk
  FEATURE = 'voice_talk'.freeze
  # One turn; the screen stops the recording here.
  MAX_SECONDS = 60
  # Room for a browser that ignores the low bitrate asked by the screen.
  MAX_BYTES = (3.megabytes / 2).to_i
  AGENT_KIND = 'coordinator'.freeze

  def initialize(account)
    @account = account
  end

  # What the screen needs before the first turn. Costs nothing.
  def options
    problem = transcription_problem
    { max_seconds: MAX_SECONDS, blocked: problem, price_per_minute_cents: problem ? nil : price_per_minute_cents,
      voices: voices }
  end

  # { text: } or { error_code: }.
  def transcribe(bytes)
    audio = Crm::Ai::AudioFile.new(bytes, max_seconds: MAX_BYTES / Crm::Ai::AudioFile::BYTES_PER_SECOND)
    result = transcriber.call(audio)
    return { error_code: result.problem } unless result.ok?

    text = result.content.to_s.strip
    text.blank? ? { error_code: 'no_speech' } : { text: text.truncate(Crm::AiTeam::MAX_QUESTION) }
  rescue Crm::Ai::MediaError => e
    { error_code: e.code }
  end

  # A Crm::Ai::Voice::Speech (or a failed Crm::Ai::Result) with the text of an
  # answer in the voice of the agent, or nil when that voice is not available.
  def speak(text, agent_id)
    agent = voice_agents.find { |item| item.id == agent_id.to_i }
    return if agent.nil?

    Crm::Ai::Voice::Speaker.new(account: @account, agent: nil, feature: FEATURE, voice: voice_of(agent))
                           .call(spoken(text))
  end

  private

  def transcriber
    Crm::Ai::Transcriber.new(account: @account, feature: FEATURE, source: CrmAiTeamAgent.for(@account, AGENT_KIND),
                             provider: Crm::Ai::AccountProvider.without_agent(@account))
  end

  def transcription_problem
    reason = Crm::AiTeam.blocked_reason(@account)
    return reason.to_s if reason

    'audio_not_accepted' if listener.nil?
  end

  # The AI that takes the audio: the main one, else the first reserve that can.
  def listener
    @listener ||= Crm::Ai::AccountChain.new(@account)
                                       .candidates(Crm::Ai::AccountProvider.without_agent(@account))
                                       .find { |item| item.options.hears_audio? }
  end

  # nil for an AI that charges the audio by tokens.
  def price_per_minute_cents
    model = Crm::Ai::Transcriber::OPENAI_MODELS[listener.provider]
    per_minute = Crm::Ai::Pricing::AUDIO_PER_MINUTE[model]
    per_minute && (per_minute * 100).round(4)
  end

  def voices
    voice_agents.map do |agent|
      voice = voice_of(agent)
      model = Crm::Ai::Voice.model_for(voice[:provider], voice[:voice_id])
      per_thousand = Crm::Ai::Voice.price_per_thousand_of(model)
      { agent_id: agent.id, agent_name: agent.name, provider: voice[:provider],
        price_per_thousand_cents: per_thousand && (per_thousand * 100).round(4) }
    end
  end

  # One agent for each different voice that has the key of its service.
  def voice_agents
    @voice_agents ||= CrmAiAgent.where(account_id: @account.id).where.not(voice_provider: nil).order(:name, :id)
                                .select { |agent| usable_voice?(agent) }
                                .uniq { |agent| voice_of(agent) }
  end

  def usable_voice?(agent)
    voice_of(agent)[:voice_id].present? && Crm::Ai::Voice.api_key(@account, agent.voice_provider).present?
  end

  def voice_of(agent)
    { provider: agent.voice_provider, speed: agent.voice_speed,
      voice_id: agent.voice_id.presence || Crm::Ai::Voice.default_voice(agent.voice_provider) }
  end

  # Without the Markdown marks, and no longer than a voice reads (the rest stays on the screen).
  def spoken(text)
    plain = text.to_s.gsub(/\[([^\]]*)\]\([^)]*\)/, '\1').gsub(/\\(?=[[:punct:]])/, '').gsub(/[*_`#>|]/, '').squish
    plain.truncate(Crm::Ai::Voice::MAX_CHARS, separator: ' ')
  end
end
