# What one agent reads of the audios, the photos, the PDFs and the videos of a
# conversation, for one answer. Audios become text once and stay with the message (the
# people of the inbox read it too); photos go to the model with the answer. PDFs:
# Crm::AiAgents::MediaPdfs. Videos: Crm::AiAgents::MediaVideos.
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

  TYPES = %i[audio image pdf video].freeze

  # Messages an agent answers: with text, or with an audio, photo, PDF or video it reads.
  def self.readable_by(agent, scope)
    types = [(:audio if agent.hear_audio?), (:image if agent.see_images?), (:pdf if agent.read_pdfs?), (:video if agent.see_videos?)].compact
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

  # run: Crm::AiAgents::RunRecorder. photos: with the pages of scanned PDFs and the readings of videos, kept between
  # the agents of the same turn.
  def initialize(agent:, message:, run:, photos: {})
    @agent = agent
    @message = message
    @conversation = message.conversation
    @run = run
    @photos = photos
  end

  def problem
    return @problem if defined?(@problem)

    @problem = not_for_this_agent || unheard_audio || unseen_photo || unread_pdf || unseen_video
  end

  # True when a file was transcribed or opened now: time passed since the turn began.
  def took_time?
    transcription.done? || pdfs.opened? || videos.opened?
  end

  # The messages of Crm::AiAgents::Transcript, also the ones with only an audio, a photo, a PDF or a video.
  def messages
    @messages ||= Crm::AiAgents::Transcript.messages(@conversation, @message.id) do |scope|
      with_media = scope.incoming.where(id: self.class.attachments_of(TYPES))
      scope.where.not(content: [nil, '']).or(with_media).includes(attachments: { file_attachment: :blob })
    end
  end

  # nil for a message without audio, photo, PDF or video.
  def item(message)
    return if media_of(message).empty?

    texts = of_type(message, :audio).map { |audio| transcript(audio) }
    photos = shown_photos(message)
    pdf_lines, pages = pdfs.lines_and_pages(of_type(message, :pdf))
    video_lines, frames, words = videos.lines_frames_and_words(of_type(message, :video))
    Crm::AiAgents::MediaText.item(
      lines: Crm::AiAgents::MediaText.lines(texts, photos) + pdf_lines + video_lines, said: texts + words,
      text: message.content.to_s.truncate(Crm::AiAgents::Transcript::MESSAGE_CHARS),
      images: photos.compact + pages + frames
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

    codes = { 'audio' => 'audio_not_accepted', 'image' => 'photo_not_accepted', 'video' => 'video_not_accepted' }
    Problem.new(codes.fetch(attachment.file_type, 'pdf_not_accepted'))
  end

  def reads?(attachment)
    return @agent.see_images? if attachment.image?
    return @agent.see_videos? if attachment.video?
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

  def unseen_video
    found = videos.problem
    found.is_a?(String) ? Problem.new(found) : found
  end

  def videos
    @videos ||= Crm::AiAgents::MediaVideos.new(agent: @agent, older: older(:video), fresh: fresh(:video), readings: @photos,
                                               transcription: transcription)
  end

  def transcription
    @transcription ||= Crm::AiAgents::MediaTranscription.new(agent: @agent, conversation: @conversation, run: @run)
  end

  def pdfs
    @pdfs ||= Crm::AiAgents::MediaPdfs.new(agent: @agent, older: older(:pdf), fresh: fresh(:pdf), pictures: @photos)
  end

  # The last photos, and of the older ones only the newest.
  def chosen_photos
    return [] unless @agent.see_images?

    @chosen_photos ||= (older(:image).last(OLDER_PHOTOS) + fresh(:image)).last(MAX_PHOTOS)
  end

  # One for each photo of the message: nil for one that does not go along.
  def shown_photos(message)
    of_type(message, :image).map { |photo| @photos[photo.id] if chosen_photos.include?(photo) }
  end

  def see(photo)
    @photos[photo.id] ||= Crm::Ai::Photo.from(Crm::AiAgents::MediaDownload.call(photo, Crm::Ai::Photo, 'photo_unreadable'))
    nil
  rescue Crm::Ai::MediaError => e
    Problem.new(e.code)
  end

  def hear(audio)
    transcription.call(audio, busy: 'audio_unreadable') do
      Crm::Ai::AudioFile.new(Crm::AiAgents::MediaDownload.call(audio, Crm::Ai::AudioFile, 'audio_unreadable'))
    end
  rescue Crm::Ai::MediaError => e
    Problem.new(e.code)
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

  def transcript(audio)
    Crm::AiAgents::MediaTranscription.text(audio)
  end
end
