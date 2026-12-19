# What one agent reads of the audios and the photos of a conversation, for one
# answer. Audios become text once and stay with the message (the people of the
# inbox read it too); photos go to the model with the answer.
#
#   media.problem  => nil, or why the customer cannot be answered by this agent:
#                     a Problem (unreadable media) or the failed Crm::Ai::Result of a transcription
#   Transcript.call(conversation, media: media)
#
# Only what the customer sent since the last answer must be readable: an older
# audio or photo that is not stays in the conversation as such (MediaText).
class Crm::AiAgents::Media
  # Same questions as Crm::Ai::Result.
  Problem = Struct.new(:code) do
    def ok?
      false
    end

    def handoff_reason
      "#{code.split('_').first}_unread"
    end

    def summary
      I18n.t("crm_ai_agents.handoff.media.#{code}")
    end
  end

  TRANSCRIPT = 'transcribed_text'.freeze
  MAX_AUDIOS = 10
  MAX_PHOTOS = 5
  # Photos from before the last answer that still go along, for "and the other one?".
  OLDER_PHOTOS = 2
  LOCK_TIME = 3.minutes
  WAIT_SECONDS = 60

  # Messages an agent answers: with text, or with an audio or photo it reads.
  def self.readable_by(agent, scope)
    types = [(:audio if agent.hear_audio?), (:image if agent.see_images?)].compact
    with_text = scope.where.not(content: [nil, ''])
    types.any? ? with_text.or(scope.where(id: attachments_of(types))) : with_text
  end

  # Unknown models are tried: only the call tells.
  def self.sees_photos?(agent)
    agent.see_images? && Crm::Ai::AccountProvider.for_agent(agent).options.sees_images? != false
  end

  def self.attachments_of(types)
    Attachment.where('attachments.message_id = messages.id').where(file_type: types).select(:message_id)
  end

  # run: Crm::AiAgents::RunRecorder. photos: kept between the agents of the same turn.
  def initialize(agent:, message:, run:, photos: {})
    @agent = agent
    @message = message
    @conversation = message.conversation
    @run = run
    @photos = photos
  end

  def problem
    return @problem if defined?(@problem)

    @problem = not_for_this_agent || unheard_audio || unseen_photo
  end

  # True when an audio was transcribed now: time passed since the turn began.
  def transcribed?
    @transcribed.present?
  end

  # The messages of Crm::AiAgents::Transcript, also the ones with only an audio or a photo.
  def messages
    @messages ||= Crm::AiAgents::Transcript.messages(@conversation, @message.id) do |scope|
      with_media = scope.incoming.where(id: self.class.attachments_of(%i[audio image]))
      scope.where.not(content: [nil, '']).or(with_media).includes(attachments: { file_attachment: :blob })
    end
  end

  # nil for a message without audio or photo.
  def item(message)
    return if media_of(message).empty?

    texts = of_type(message, :audio).map { |audio| transcript(audio) }
    photos = of_type(message, :image).map { |photo| @photos[photo.id] if chosen_photos.include?(photo) }
    Crm::AiAgents::MediaText.item(
      lines: texts.map { |text| Crm::AiAgents::MediaText.audio(text) } + photos.map { |photo| Crm::AiAgents::MediaText.photo(photo) },
      said: texts, text: message.content.to_s.truncate(Crm::AiAgents::Transcript::MESSAGE_CHARS), images: photos.compact
    )
  end

  private

  # Another agent passed the conversation here, and the message is only an audio or photo that this one does not read.
  def not_for_this_agent
    return if @message.content.present?

    # Read again: the previous agent may have transcribed it now.
    media = messages.select { |message| message.id == @message.id }.flat_map { |message| media_of(message) }
    not_accepted(media.first) unless media.any? { |attachment| reads?(attachment) }
  end

  def not_accepted(attachment)
    Problem.new(attachment.audio? ? 'audio_not_accepted' : 'photo_not_accepted') if attachment
  end

  def reads?(attachment)
    return @agent.see_images? if attachment.image?

    @agent.hear_audio? || transcript(attachment).present?
  end

  def unheard_audio
    return unless @agent.hear_audio?

    fresh(:audio).last(MAX_AUDIOS).each do |audio|
      failure = hear(audio)
      return failure if failure
    end
    nil
  end

  def unseen_photo
    return unless @agent.see_images?

    return (Problem.new('photo_not_accepted') if fresh(:image).any?) unless self.class.sees_photos?(@agent)

    chosen_photos.each do |photo|
      failure = see(photo)
      return failure if failure && fresh(:image).include?(photo)
    end
    nil
  end

  # The last photos, and of the older ones only the newest.
  def chosen_photos
    return [] unless @agent.see_images?

    @chosen_photos ||= begin
      all = messages.select(&:incoming?).flat_map { |message| of_type(message, :image) }
      ((all - fresh(:image)).last(OLDER_PHOTOS) + fresh(:image)).last(MAX_PHOTOS)
    end
  end

  def see(photo)
    @photos[photo.id] ||= Crm::Ai::Photo.from(download(photo, Crm::Ai::Photo, 'photo_unreadable'))
    nil
  rescue Crm::Ai::MediaError => e
    Problem.new(e.code)
  end

  # Two messages in a row may need the same audio at the same time: one transcribes, the other waits.
  def hear(audio)
    WAIT_SECONDS.times do
      return if transcript(audio.reload)

      failure = nil
      held = Redis::LockManager.new.with_lock("crm_ai_audio:#{audio.id}", LOCK_TIME) do
        failure = transcribe(audio) unless heard_meanwhile?(audio)
      end
      return failure if held

      sleep(1)
    end
    Problem.new('audio_unreadable')
  end

  def heard_meanwhile?(audio)
    !transcript(audio.reload).nil?
  end

  def transcribe(audio)
    file = Crm::Ai::AudioFile.new(download(audio, Crm::Ai::AudioFile, 'audio_unreadable'))
    result = Crm::Ai::Transcriber.new(account: @conversation.account, agent: @agent, conversation: @conversation).call(file)
    @run.audio(@agent, result)
    return result unless result.ok?

    @transcribed = true
    keep(audio, result.content)
  rescue Crm::Ai::MediaError => e
    Problem.new(e.code)
  end

  # The text shows up under the audio in the conversation.
  def keep(audio, text)
    audio.update_column(:meta, audio.meta.to_h.merge(TRANSCRIPT => text)) # rubocop:disable Rails/SkipsModelValidations
    Message.find(audio.message_id).send_update_event
    nil
  end

  def download(attachment, reader, unreadable)
    raise Crm::Ai::MediaError, unreadable unless attachment.file.attached?

    reader.check_size!(attachment.file.blob.byte_size)
    attachment.file.blob.open(&:read)
  rescue Crm::Ai::MediaError
    raise
  rescue StandardError => e
    Rails.logger.warn("[CRM AI agents] attachment #{attachment.id} not downloaded: #{e.class}")
    raise Crm::Ai::MediaError, unreadable
  end

  def fresh(type)
    @fresh ||= messages.select { |message| message.incoming? && message.id > last_answer_id && message.created_at > given_back_at }
    @fresh.flat_map { |message| of_type(message, type) }
  end

  def last_answer_id
    @last_answer_id ||= messages.reverse.find(&:outgoing?)&.id.to_i
  end

  # What people already looked at, before giving the conversation back, does not call them again.
  def given_back_at
    @given_back_at ||= CrmAiHandoff.where(conversation_id: @conversation.id).maximum(:released_at) || Time.zone.at(0)
  end

  # Only of the customer.
  def media_of(message)
    message.incoming? ? of_type(message, :audio) + of_type(message, :image) : []
  end

  def of_type(message, type)
    message.attachments.select { |attachment| attachment.file_type == type.to_s }.sort_by(&:id)
  end

  # nil when the audio was not transcribed; blank when nobody speaks in it.
  def transcript(audio)
    audio.meta.to_h[TRANSCRIPT]
  end
end
