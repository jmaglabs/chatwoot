# What one agent reads of the audios, the photos and the PDFs of a conversation, for
# one answer. Audios become text once and stay with the message (the people of the
# inbox read it too); photos go to the model with the answer. PDFs: Crm::AiAgents::MediaPdfs.
#
#   media.problem  => nil, or why the customer cannot be answered by this agent:
#                     a Problem (unreadable media) or the failed Crm::Ai::Result of a transcription
#   Transcript.call(conversation, media: media)
#
# Only what the customer sent since the last answer must be readable: an older
# one that is not stays in the conversation as such (MediaText).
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

  TYPES = %i[audio image pdf].freeze

  # Messages an agent answers: with text, or with an audio, photo or PDF it reads.
  def self.readable_by(agent, scope)
    types = [(:audio if agent.hear_audio?), (:image if agent.see_images?), (:pdf if agent.read_pdfs?)].compact
    with_text = scope.where.not(content: [nil, ''])
    types.any? ? with_text.or(scope.where(id: attachments_of(types))) : with_text
  end

  def self.sees_photos?(agent)
    agent.see_images? && model_sees_images?(agent)
  end

  # Unknown models are tried: only the call tells.
  def self.model_sees_images?(agent)
    Crm::Ai::AccountProvider.for_agent(agent).options.sees_images? != false
  end

  def self.attachments_of(types)
    attachments = Attachment.where('attachments.message_id = messages.id')
    found = attachments.where(file_type: types - [:pdf])
    found = found.or(Crm::AiAgents::MediaPdfs.among(attachments)) if types.include?(:pdf)
    found.select(:message_id)
  end

  # run: Crm::AiAgents::RunRecorder. photos: with the pages of scanned PDFs, kept between the agents of the same turn.
  def initialize(agent:, message:, run:, photos: {})
    @agent = agent
    @message = message
    @conversation = message.conversation
    @run = run
    @photos = photos
  end

  def problem
    return @problem if defined?(@problem)

    @problem = not_for_this_agent || unheard_audio || unseen_photo || unread_pdf
  end

  # True when an audio was transcribed or a PDF opened now: time passed since the turn began.
  def took_time?
    @transcribed.present? || pdfs.opened?
  end

  # The messages of Crm::AiAgents::Transcript, also the ones with only an audio, a photo or a PDF.
  def messages
    @messages ||= Crm::AiAgents::Transcript.messages(@conversation, @message.id) do |scope|
      with_media = scope.incoming.where(id: self.class.attachments_of(TYPES))
      scope.where.not(content: [nil, '']).or(with_media).includes(attachments: { file_attachment: :blob })
    end
  end

  # nil for a message without audio, photo or PDF.
  def item(message)
    return if media_of(message).empty?

    texts = of_type(message, :audio).map { |audio| transcript(audio) }
    photos = of_type(message, :image).map { |photo| @photos[photo.id] if chosen_photos.include?(photo) }
    pdf_lines, pages = pdfs.lines_and_pages(of_type(message, :pdf))
    Crm::AiAgents::MediaText.item(
      lines: Crm::AiAgents::MediaText.lines(texts, photos) + pdf_lines, said: texts,
      text: message.content.to_s.truncate(Crm::AiAgents::Transcript::MESSAGE_CHARS),
      images: photos.compact + pages
    )
  end

  private

  # Another agent passed the conversation here, and the message is only a file that this one does not read.
  def not_for_this_agent
    return if @message.content.present?

    # Read again: the previous agent may have transcribed it now.
    media = messages.select { |message| message.id == @message.id }.flat_map { |message| media_of(message) }
    not_accepted(media.first) unless media.any? { |attachment| reads?(attachment) }
  end

  def not_accepted(attachment)
    return if attachment.nil?

    Problem.new({ 'audio' => 'audio_not_accepted', 'image' => 'photo_not_accepted' }.fetch(attachment.file_type, 'pdf_not_accepted'))
  end

  def reads?(attachment)
    return @agent.see_images? if attachment.image?
    return pdfs.readable?(attachment) unless attachment.audio?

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

  def unread_pdf
    code = pdfs.problem
    Problem.new(code) if code
  end

  def pdfs
    @pdfs ||= Crm::AiAgents::MediaPdfs.new(agent: @agent, older: older(:pdf), fresh: fresh(:pdf), pictures: @photos)
  end

  # The last photos, and of the older ones only the newest.
  def chosen_photos
    return [] unless @agent.see_images?

    @chosen_photos ||= (older(:image).last(OLDER_PHOTOS) + fresh(:image)).last(MAX_PHOTOS)
  end

  def see(photo)
    @photos[photo.id] ||= Crm::Ai::Photo.from(Crm::AiAgents::MediaDownload.call(photo, Crm::Ai::Photo, 'photo_unreadable'))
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
    file = Crm::Ai::AudioFile.new(Crm::AiAgents::MediaDownload.call(audio, Crm::Ai::AudioFile, 'audio_unreadable'))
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

  def fresh(type)
    @fresh ||= messages.select { |message| message.incoming? && message.id > last_answer_id && message.created_at > given_back_at }
    @fresh.flat_map { |message| of_type(message, type) }
  end

  def older(type)
    messages.select(&:incoming?).flat_map { |message| of_type(message, type) } - fresh(type)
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
    message.incoming? ? TYPES.flat_map { |type| of_type(message, type) } : []
  end

  def of_type(message, type)
    message.attachments.select do |attachment|
      type == :pdf ? Crm::AiAgents::MediaPdfs.pdf?(attachment) : attachment.file_type == type.to_s
    end.sort_by(&:id)
  end

  # nil when the audio was not transcribed; blank when nobody speaks in it.
  def transcript(audio)
    audio.meta.to_h[TRANSCRIPT]
  end
end
