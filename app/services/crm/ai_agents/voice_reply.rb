# Respostas em áudio of one answer (Crm::Ai::Voice): when the agent answers in
# audio here (always, or when the customer sent an audio), the answer is read
# aloud before the conversation lock, as the model call is, and goes as a voice
# message with the text as its message content: the team reads it, WhatsApp
# sends only the audio. Links go after it in text, as nobody can click a link
# that is heard.
#
# Anything that stops the audio (a channel without audio, a long answer, no
# voice service, an error of the service) sends the same answer in text, and
# the reason goes to Execuções. Only a plain answer is read: a handoff or a
# transfer never is.
class Crm::AiAgents::VoiceReply
  # Channels that send an audio with its text and show only the audio to the customer
  # (every WhatsApp provider), or both (the site chat).
  AUDIO_CHANNELS = %w[Channel::Whatsapp Channel::WebWidget].freeze
  LINK = %r{\b(?:https?://|www\.)[^\s<>()]*[^\s<>().,;:!?]}i
  MARKS = /\*\*|__|[*_`#>~]|^\s*[-•]\s+/

  def initialize(agent:, conversation:, message:, run:)
    @agent = agent
    @conversation = conversation
    @message = message
    @run = run
  end

  # Outside the conversation lock. Returns self.
  def prepare(result)
    return self unless wanted? && plain_reply?(result)

    @text = result.content.to_s.strip
    reason = skip_reason
    return tap { @run.voice(@agent, reason: reason, provider: @agent.voice_provider) } if reason

    speech = Crm::Ai::Voice::Speaker.new(account: @conversation.account, agent: @agent, conversation: @conversation).call(spoken)
    @blob = upload(speech) if speech.ok?
    @run.voice(@agent, reason: (@upload_failed ? 'upload_failed' : speech.problem), usage: speech.usage, provider: @agent.voice_provider)
    self
  end

  # Inside the conversation lock: the queued rows of the audio and its links, or nil
  # when the answer goes in text.
  def deliver(content)
    return if @blob.nil? || content.to_s.strip != @text

    rows = enqueue(body, attachment: { blob_id: @blob.id, voice: true })
    rows += enqueue(links.join("\n")) if links.any?
    @used = true
    rows
  end

  # The audio of an answer that was not sent (another agent took the turn, a person took over).
  def discard
    @blob&.purge_later unless @used
  end

  private

  def wanted?
    case @agent.voice_reply
    when 'always' then true
    when 'when_audio' then @message.attachments.any? { |attachment| attachment.file_type.to_s == 'audio' }
    else false
    end
  end

  def plain_reply?(result)
    return false unless result.respond_to?(:ok?) && result.ok? && result.content.present?

    names = result.tool_calls.map { |call| call[:name].to_s }
    names.none? { |name| [Crm::AiAgents::HandoffTool.tool_name, Crm::AiAgents::TransferTool.tool_name].include?(name) } &&
      !Crm::AiAgents::PromiseCheck.promised?(result.content, result.tool_calls)
  end

  def skip_reason
    return 'channel_no_audio' unless AUDIO_CHANNELS.include?(@conversation.inbox&.channel_type)
    return 'no_voice' unless voice_chosen?
    return 'only_link' if spoken.blank?

    'too_long' if spoken.length > Crm::Ai::Voice::MAX_CHARS
  end

  # A service without a voice of its own (ElevenLabs, Inworld): the agent must have chosen one.
  def voice_chosen?
    @agent.voice_provider.present? && (@agent.voice_id.present? || Crm::Ai::Voice.default_voice(@agent.voice_provider).present?)
  end

  # The answer without its links, as the team reads it.
  def body
    @body ||= @text.gsub(LINK, '').gsub(/[ \t]+([,.;:!?])/, '\1').gsub(/[ \t]{2,}/, ' ').strip
  end

  # What is read aloud: no formatting marks nor emojis.
  def spoken
    @spoken ||= body.gsub(MARKS, '').gsub(/\p{Extended_Pictographic}\uFE0F?/, '').gsub(/[ \t]{2,}/, ' ').strip
  end

  def links
    @links ||= @text.scan(LINK).map { |link| link.sub(/[.,;:!?]+\z/, '') }.uniq
  end

  def upload(speech)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(speech.audio), filename: speech.filename, content_type: speech.content_type,
                                           identify: false)
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] voice reply not saved for conversation #{@conversation.id}: #{e.class}")
    @upload_failed = true
    nil
  end

  def enqueue(content, attachment: nil)
    Array(Crm::Outbound.enqueue(conversation: @conversation, content: content, source_type: Crm::AiAgents::OUTBOUND_SOURCE,
                                source_id: @message.id, sender: @agent.agent_bot, payload: attachment ? { attachment: attachment } : {}))
  end
end
