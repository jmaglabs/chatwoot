# The videos of a conversation, for one answer of an agent (part of Crm::AiAgents::Media).
# The model gets a few still frames of each one (Crm::Ai::VideoFile) and what is said
# in it, transcribed like an audio and kept with the message. The frames are taken
# again when an answer needs them.
class Crm::AiAgents::MediaVideos
  MAX_VIDEOS = 2
  # Videos from before the last answer that still go along.
  OLDER_VIDEOS = 1

  # words: the transcript (blank when nobody speaks), :silent without sound, :not_heard
  # when the provider of the agent cannot hear it.
  Reading = Struct.new(:seconds, :frames, :words)

  # readings: { attachment id => Reading }, kept between the agents of the same turn.
  # transcription: Crm::AiAgents::MediaTranscription.
  def initialize(agent:, older:, fresh:, readings:, transcription:)
    @agent = agent
    @fresh = fresh
    @chosen = (older.last(OLDER_VIDEOS) + fresh).last(MAX_VIDEOS)
    @readings = readings
    @transcription = transcription
  end

  # Code of Crm::Ai::MediaError, the failed Crm::Ai::Result of a transcription, or nil.
  # Only a video sent since the last answer can stop the agent.
  def problem
    return unless @agent.see_videos?
    return ('video_not_accepted' if @fresh.any?) unless sees?

    @chosen.reverse_each do |video|
      failure = read(video)
      return failure if failure && @fresh.include?(video)
    end
    nil
  end

  # True when a file was opened now: time passed since the turn began.
  def opened?
    @opened.present?
  end

  # For one message: [lines of Crm::AiAgents::MediaText, frames, what was said]
  def lines_frames_and_words(videos)
    readings = videos.map { |video| reading_of(video) }
    words = videos.zip(readings).map { |video, reading| reading ? reading.words : Crm::AiAgents::MediaTranscription.text(video) }
    [readings.zip(words).map { |reading, said| Crm::AiAgents::MediaText.video(reading, said) },
     readings.compact.flat_map(&:frames), words.grep(String)]
  end

  private

  def sees?
    return @sees if defined?(@sees)

    @sees = Crm::AiAgents::Media.model_sees_images?(@agent)
  end

  def reading_of(video)
    @readings[video.id] if @agent.see_videos? && @chosen.include?(video) && sees?
  end

  def read(video)
    return if @readings.key?(video.id)

    seconds, frames, sound = watch(video)
    failure, words = hear(video, sound)
    return failure if failure

    @readings[video.id] = Reading.new(seconds, frames, words)
    nil
  rescue Crm::Ai::MediaError => e
    e.code
  end

  # [seconds, frames, Crm::Ai::AudioFile still to transcribe or nil]
  def watch(video)
    @opened = true
    Crm::AiAgents::MediaDownload.with_file(video, Crm::Ai::VideoFile, 'video_unreadable') do |path|
      Crm::Ai::VideoFile.open(path) do |file|
        frames = file.frames
        [file.seconds, frames, (sound_of(file) if Crm::AiAgents::MediaTranscription.text(video).nil?)]
      end
    end
  end

  # :silent without sound; :not_heard when it has one that cannot be taken out.
  def sound_of(file)
    file.sound || :silent
  rescue Crm::Ai::MediaError
    :not_heard
  end

  # [failed Crm::Ai::Result or nil, words]
  def hear(video, sound)
    return [nil, sound] if sound.is_a?(Symbol)

    failure = @transcription.call(video, busy: 'video_unreadable') { sound } if sound
    # An older video goes on with its frames only.
    return [(failure if @fresh.include?(video)), :not_heard] if failure

    [nil, Crm::AiAgents::MediaTranscription.text(video.reload)]
  rescue Crm::Ai::MediaError => e
    # Neither the provider of the agent nor a reserve takes audio.
    raise unless e.kind == 'audio'

    [nil, :not_heard]
  end
end
