# An audio or a photo sent in the test screen of an agent, read the way a real
# one is (Crm::AiAgents::Media). Nothing stays in the account: the audio becomes text,
# and the photo waits PHOTO_TIME outside the database, for the answers of this test.
class Crm::AiAgents::TestMedia
  # message: key of CrmAiAgent.error_text.
  class Refused < StandardError; end
  class PhotoGone < StandardError; end

  PHOTO_TIME = 1.hour
  # What browsers say of an audio file besides audio/*.
  AUDIO_TYPES = %w[video/mp4 video/webm video/ogg application/ogg].freeze

  def self.photo(account, token)
    bytes = Redis::Alfred.get(photo_key(account, token))
    raise PhotoGone if bytes.blank?

    Crm::Ai::Photo.ready(Base64.strict_decode64(bytes))
  end

  def self.photo_key(account, token)
    "crm_ai_test_photo:#{account.id}:#{token}"
  end

  def initialize(agent:, file:, config: nil, answering_id: nil)
    raise Refused, 'test_media_unknown' unless file.respond_to?(:read) && file.respond_to?(:content_type)

    @answering = Crm::AiAgents::TestRun.resolve(agent, config, answering_id).last
    @file = file
  end

  def perform
    raise Refused, 'test_media_unknown' if kind.nil?
    raise Refused, 'test_media_off' unless kind == 'audio' ? @answering.hear_audio? : @answering.see_images?

    kind == 'audio' ? hear : see
  rescue Crm::Ai::MediaError => e
    problem = Crm::AiAgents::Media::Problem.new(e.code)
    report(error: problem.code, handoff: handoff(problem.handoff_reason, problem.summary, @answering.handoff_message))
  end

  private

  def kind
    type = @file.content_type.to_s
    return 'photo' if type.start_with?('image/')

    'audio' if type.start_with?('audio/') || AUDIO_TYPES.include?(type)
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
    token = SecureRandom.urlsafe_base64(24)
    Redis::Alfred.setex(self.class.photo_key(@answering.account, token), Base64.strict_encode64(photo.bytes), PHOTO_TIME)
    report(photo: token)
  end

  def handoff(reason, summary, message)
    { reason: reason, summary: summary, message: message.presence }
  end

  # The same keys of Crm::AiAgents::TestRun.
  def report(usage: nil, **details)
    {
      agent_id: @answering.id, agent_name: @answering.name, kind: kind, text: nil, photo: nil, handoff: nil, error: nil,
      model: usage&.model, input_tokens: usage&.input_tokens.to_i, output_tokens: usage&.output_tokens.to_i,
      cost_cents: usage&.cost_cents.to_f, latency_ms: usage&.latency_ms
    }.merge(details)
  end
end
