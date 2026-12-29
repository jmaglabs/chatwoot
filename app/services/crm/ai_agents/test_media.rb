# An audio, a photo or a PDF sent in the test screen of an agent, read the way a real
# one is (Crm::AiAgents::Media). Nothing stays in the account: the audio becomes text,
# and the photo or PDF waits FILE_TIME outside the database, for the answers of this test.
class Crm::AiAgents::TestMedia
  # message: key of CrmAiAgent.error_text.
  class Refused < StandardError; end
  class PhotoGone < StandardError; end
  class PdfGone < StandardError; end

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

  def initialize(agent:, file:, config: nil, answering_id: nil)
    raise Refused, 'test_media_unknown' unless file.respond_to?(:read) && file.respond_to?(:content_type)

    @answering = Crm::AiAgents::TestRun.resolve(agent, config, answering_id).last
    @file = file
  end

  def perform
    raise Refused, 'test_media_unknown' if kind.nil?
    raise Refused, 'test_media_off' unless reads_kind?

    { 'audio' => -> { hear }, 'photo' => -> { see }, 'pdf' => -> { open_pdf } }.fetch(kind).call
  rescue Crm::Ai::MediaError => e
    problem = Crm::AiAgents::Media::Problem.new(e.code)
    report(error: problem.code, handoff: handoff(problem.handoff_reason, problem.summary, @answering.handoff_message))
  end

  private

  def kind
    type = @file.content_type.to_s
    return 'photo' if type.start_with?('image/')
    return 'pdf' if type == Crm::Ai::PdfFile::CONTENT_TYPE || (NO_TYPE.include?(type) && filename.downcase.end_with?('.pdf'))

    'audio' if type.start_with?('audio/') || AUDIO_TYPES.include?(type)
  end

  def filename
    @file.original_filename.to_s
  end

  def reads_kind?
    { 'audio' => @answering.hear_audio?, 'photo' => @answering.see_images?, 'pdf' => @answering.read_pdfs? }.fetch(kind)
  end

  def hear
    Crm::Ai::AudioFile.check_size!(@file.size)
    audio = Crm::Ai::AudioFile.new(@file.read)
    result = Crm::Ai::Transcriber.new(account: @answering.account, agent: @answering, feature: 'test').call(audio)
    return report(usage: result.usage, text: result.content) if result.ok?

    report(usage: result.usage, error: (result.blocked_reason || result.error_code).to_s, handoff: handoff('ai_unavailable', nil, nil))
  end

  def see
    raise Crm::Ai::MediaError, 'photo_not_accepted' unless Crm::AiAgents::Media.sees_photos?(@answering)

    Crm::Ai::Photo.check_size!(@file.size)
    photo = Crm::Ai::Photo.from(@file.read)
    report(photo: keep(:photo_key, Base64.strict_encode64(photo.bytes)))
  end

  def open_pdf
    Crm::Ai::PdfFile.check_size!(@file.size)
    pdf = Crm::Ai::PdfFile.new(@file.read)
    content = pdf.content
    raise Crm::Ai::MediaError, 'pdf_scan' if content['scan'] && !Crm::AiAgents::Media.model_sees_images?(@answering)

    pictures = content['scan'] ? pdf.pictures(Crm::AiAgents::MediaPdfs::MAX_PICTURES) : []
    report(pdf: keep(:pdf_key, { name: filename, content: content,
                                 pictures: pictures.map { |picture| Base64.strict_encode64(picture.bytes) } }.to_json))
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
      agent_id: @answering.id, agent_name: @answering.name, kind: kind, text: nil, photo: nil, pdf: nil, handoff: nil, error: nil,
      model: usage&.model, input_tokens: usage&.input_tokens.to_i, output_tokens: usage&.output_tokens.to_i,
      cost_cents: usage&.cost_cents.to_f, latency_ms: usage&.latency_ms
    }.merge(details)
  end
end
