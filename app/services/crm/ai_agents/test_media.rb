# An audio, a photo, a PDF or a video sent in the test screen of an agent, read the way a
# real one is (Crm::AiAgents::Media). Nothing stays in the account: the audio becomes text,
# and the photo, PDF or video waits FILE_TIME outside the database, for the answers of this test.
class Crm::AiAgents::TestMedia
  # message: key of CrmAiAgent.error_text.
  class Refused < StandardError; end
  class PhotoGone < StandardError; end
  class PdfGone < StandardError; end
  class VideoGone < StandardError; end

  FILE_TIME = 1.hour
  # What browsers say of an audio file besides audio/*.
  AUDIO_TYPES = %w[video/mp4 video/webm video/ogg application/ogg].freeze

  # What a browser says of a file that the device does not know.
  NO_TYPE = ['', 'application/octet-stream'].freeze

  def self.photo(account, token)
    bytes = Redis::Alfred.get(photo_key(account, token))
    raise PhotoGone if bytes.blank?

    Crm::Ai::Photo.ready(Base64.strict_decode64(bytes))
  end

  def self.photo_key(account, token)
    "crm_ai_test_photo:#{account.id}:#{token}"
  end

  # { 'name', 'content' (Crm::Ai::PdfFile#content), 'pictures' => [Crm::Ai::Photo] }
  def self.pdf(account, token)
    saved = Redis::Alfred.get(pdf_key(account, token))
    raise PdfGone if saved.blank?

    pdf = JSON.parse(saved)
    pdf.merge('pictures' => pdf['pictures'].map { |bytes| Crm::Ai::Photo.ready(Base64.strict_decode64(bytes)) })
  end

  def self.pdf_key(account, token)
    "crm_ai_test_pdf:#{account.id}:#{token}"
  end

  # Crm::AiAgents::MediaVideos::Reading
  def self.video(account, token)
    saved = Redis::Alfred.get(video_key(account, token))
    raise VideoGone if saved.blank?

    video = JSON.parse(saved)
    frames = video['frames'].map { |bytes| Crm::Ai::Photo.ready(Base64.strict_decode64(bytes)) }
    Crm::AiAgents::MediaVideos::Reading.new(video['seconds'], frames, video['mark']&.to_sym || video['words'].to_s)
  end

  def self.video_key(account, token)
    "crm_ai_test_video:#{account.id}:#{token}"
  end

  def initialize(agent:, file:, config: nil, answering_id: nil)
    raise Refused, 'test_media_unknown' unless file.respond_to?(:read) && file.respond_to?(:content_type)

    @answering = Crm::AiAgents::TestRun.resolve(agent, config, answering_id).last
    @file = file
  end

  def perform
    raise Refused, 'test_media_unknown' if kind.nil?
    raise Refused, 'test_media_off' unless reads_kind?

    { 'audio' => -> { hear }, 'photo' => -> { see }, 'pdf' => -> { open_pdf }, 'video' => -> { watch } }.fetch(kind).call
  rescue Crm::Ai::MediaError => e
    problem = Crm::AiAgents::Media::Problem.new(e.code)
    report(error: problem.code, handoff: handoff(problem.handoff_reason, problem.summary, @answering.handoff_message))
  end

  private

  def kind
    type = @file.content_type.to_s
    return 'photo' if type.start_with?('image/')
    return 'pdf' if pdf_type?(type)
    return 'audio' if sound_only?(type)

    'video' if type.start_with?('video/') || AUDIO_TYPES.include?(type)
  end

  def pdf_type?(type)
    type == Crm::Ai::PdfFile::CONTENT_TYPE || (NO_TYPE.include?(type) && filename.downcase.end_with?('.pdf'))
  end

  def sound_only?(type)
    type.start_with?('audio/') || (AUDIO_TYPES.include?(type) && !(@answering.see_videos? && pictured?))
  end

  # A file that browsers call a video may have only sound: it is heard as an audio.
  def pictured?
    return @pictured if defined?(@pictured)

    @pictured = with_video(&:picture?)
  rescue Crm::Ai::MediaError => e
    # What is wrong with a video is said when it is watched. Ogg is the one sound that
    # browsers call a video and the video reader does not know: it is heard.
    @pictured = e.code != 'video_format' || !ogg?
  end

  def ogg?
    @file.rewind
    @file.read(4) == 'OggS'.b
  end

  def content
    @file.rewind
    @file.read
  end

  def filename
    @file.original_filename.to_s
  end

  def reads_kind?
    { 'audio' => @answering.hear_audio?, 'photo' => @answering.see_images?, 'pdf' => @answering.read_pdfs?,
      'video' => @answering.see_videos? }.fetch(kind)
  end

  def hear
    Crm::Ai::AudioFile.check_size!(@file.size)
    result = transcribe(Crm::Ai::AudioFile.new(content))
    return report(usage: result.usage, text: result.content) if result.ok?

    report(usage: result.usage, error: (result.blocked_reason || result.error_code).to_s, handoff: handoff('ai_unavailable', nil, nil))
  end

  def see
    raise Crm::Ai::MediaError, 'photo_not_accepted' unless Crm::AiAgents::Media.sees_photos?(@answering)

    Crm::Ai::Photo.check_size!(@file.size)
    photo = Crm::Ai::Photo.from(content)
    report(photo: keep(:photo_key, Base64.strict_encode64(photo.bytes)))
  end

  def open_pdf
    Crm::Ai::PdfFile.check_size!(@file.size)
    pdf = Crm::Ai::PdfFile.new(content)
    found = pdf.content
    raise Crm::Ai::MediaError, 'pdf_scan' if found['scan'] && !Crm::AiAgents::Media.model_sees_images?(@answering)

    pictures = found['scan'] ? pdf.pictures(Crm::AiAgents::MediaPdfs::MAX_PICTURES) : []
    report(pdf: keep(:pdf_key, { name: filename, content: found, pictures: encode(pictures) }.to_json))
  end

  def watch
    raise Crm::Ai::MediaError, 'video_not_accepted' unless Crm::AiAgents::Media.model_sees_images?(@answering)

    with_video do |video|
      frames = video.frames
      words, usage, failure = listen(video)
      next report(usage: usage, error: failure, handoff: handoff('ai_unavailable', nil, nil)) if failure

      report(usage: usage, text: (words if words.is_a?(String)), video: keep(:video_key, saved_video(video.seconds, frames, words)))
    end
  end

  def with_video(&)
    Crm::Ai::VideoFile.check_size!(@file.size)
    Tempfile.create('video', binmode: true) do |copy|
      copy.write(content)
      copy.flush
      Crm::Ai::VideoFile.open(copy.path, &)
    end
  end

  # [words as in Crm::AiAgents::MediaVideos::Reading, usage, why the transcription failed]
  def listen(video)
    sound = video.sound
    return [:silent] if sound.nil?

    result = transcribe(sound)
    result.ok? ? [result.content, result.usage] : [nil, result.usage, (result.blocked_reason || result.error_code).to_s]
  rescue Crm::Ai::MediaError
    [:not_heard]
  end

  def saved_video(seconds, frames, words)
    said = words.is_a?(Symbol) ? { mark: words } : { words: words }
    { seconds: seconds, frames: encode(frames) }.merge(said).to_json
  end

  def encode(pictures)
    pictures.map { |picture| Base64.strict_encode64(picture.bytes) }
  end

  def transcribe(audio)
    Crm::Ai::Transcriber.new(account: @answering.account, agent: @answering, feature: 'test').call(audio)
  end

  def keep(key, value)
    SecureRandom.urlsafe_base64(24).tap { |token| Redis::Alfred.setex(self.class.public_send(key, @answering.account, token), value, FILE_TIME) }
  end

  def handoff(reason, summary, message)
    { reason: reason, summary: summary, message: message.presence }
  end

  # The same keys of Crm::AiAgents::TestRun.
  def report(usage: nil, **details)
    {
      agent_id: @answering.id, agent_name: @answering.name, kind: kind, text: nil, photo: nil, pdf: nil, video: nil, handoff: nil, error: nil,
      model: usage&.model, input_tokens: usage&.input_tokens.to_i, output_tokens: usage&.output_tokens.to_i,
      cost_cents: usage&.cost_cents.to_f, latency_ms: usage&.latency_ms
    }.merge(details)
  end
end
