# One video of the customer as the AI reads it: a few small frames spread over it and
# its sound in one track, which is transcribed like an audio. ffmpeg runs in child
# processes with limits (Crm::Knowledge::LimitedProcess) and reads only the local
# file: the format is seen in the bytes and told to it, so that a playlist or any
# other list of addresses that calls itself a video is never followed.
# Raises Crm::Ai::MediaError when the video cannot be read.
#
#   Crm::Ai::VideoFile.open(path) { |video| [video.frames, video.sound] }
class Crm::Ai::VideoFile
  MAX_BYTES = 50.megabytes
  MAX_SECONDS = 5.minutes.to_i
  MAX_PIXELS = 4096 * 2304
  # One frame for every 2 seconds, up to 6: enough to know what it shows, at a small cost.
  MAX_FRAMES = 6
  SECONDS_PER_FRAME = 2
  # Longest side of a frame.
  MAX_SIDE = 768
  SCALE = "scale=w='min(#{MAX_SIDE},iw)':h='min(#{MAX_SIDE},ih)':force_original_aspect_ratio=decrease:force_divisible_by=2".freeze
  SAMPLE_RATE = 16_000
  PROBE_ENTRIES = 'format=duration:stream=codec_type,width,height:stream_disposition=attached_pic'.freeze
  # For everything ffmpeg does with one video.
  TOTAL_SECONDS = 60
  MEMORY = 1.5.gigabytes.to_i
  PROBE_LIMITS = { seconds: 10, file_size: 1.megabyte }.freeze
  FRAME_LIMITS = { seconds: 20, file_size: 5.megabytes }.freeze
  SOUND_LIMITS = { seconds: 40, file_size: 20.megabytes }.freeze
  COPY_LIMITS = { seconds: 20, file_size: (MAX_BYTES * 2) }.freeze

  # Also asked before the file is downloaded.
  def self.check_size!(size)
    raise Crm::Ai::MediaError, 'video_too_big' if size.to_i > MAX_BYTES
  end

  # The files made while reading are erased when the block ends.
  def self.open(path)
    Dir.mktmpdir('video') { |folder| yield new(path, folder) }
  end

  def initialize(path, folder)
    self.class.check_size!(File.size(path))
    @path = path.to_s
    @folder = folder
    @format = detect_format
    raise Crm::Ai::MediaError, 'video_format' if @format.nil?

    @deadline = now + TOTAL_SECONDS
  end

  # False for a file with only sound.
  def picture?
    streams.any? { |stream| stream['codec_type'] == 'video' && stream.dig('disposition', 'attached_pic') != 1 }
  end

  def seconds
    @seconds ||= check_length!(duration || copied_duration)
  end

  # Crm::Ai::Photo, in the order they appear.
  def frames
    check_picture!
    count = (seconds / SECONDS_PER_FRAME).ceil.clamp(1, MAX_FRAMES)
    pictures = Array.new(count) { |index| frame(index, seconds * (index + 0.5) / count) }.compact
    raise Crm::Ai::MediaError, 'video_unreadable' if pictures.empty?

    pictures
  end

  # The sound as a Crm::Ai::AudioFile, or nil when the video has none.
  def sound
    return if streams.none? { |stream| stream['codec_type'] == 'audio' }

    seconds
    target = File.join(@folder, 'sound.flac')
    status = ffmpeg(SOUND_LIMITS, *input, '-map', '0:a:0', '-vn', '-ac', '1', '-ar', SAMPLE_RATE.to_s, '-sample_fmt', 's16',
                    '-t', MAX_SECONDS.to_s, '-f', 'flac', target)
    raise Crm::Ai::MediaError, 'video_unreadable' unless succeeded?(status) && File.size?(target)

    Crm::Ai::AudioFile.new(File.binread(target))
  end

  private

  def check_picture!
    raise Crm::Ai::MediaError, 'video_unreadable' unless picture?

    too_large = streams.any? { |stream| stream['width'].to_i * stream['height'].to_i > MAX_PIXELS }
    raise Crm::Ai::MediaError, 'video_too_big' if too_large
  end

  def check_length!(value)
    raise Crm::Ai::MediaError, 'video_unreadable' if value.nil?
    # Recorders round up: a second over is the same video.
    raise Crm::Ai::MediaError, 'video_too_long' if value > MAX_SECONDS + 1

    value
  end

  def frame(index, position)
    target = File.join(@folder, "frame-#{index}.jpg")
    status = ffmpeg(FRAME_LIMITS, '-ss', format('%.3f', position), *input, '-map', '0:V:0', '-frames:v', '1', '-vf', SCALE,
                    '-pix_fmt', 'yuvj420p', '-q:v', '4', '-f', 'mjpeg', target)
    # The last moments of a file may have no picture any more.
    Crm::Ai::Photo.ready(File.binread(target)) if succeeded?(status) && File.size?(target)
  end

  def input(path = @path, format = @format)
    ['-protocol_whitelist', 'file', '-threads', '1', '-f', format, '-i', "file:#{path}"]
  end

  def probe
    @probe ||= probe_file(@path)
  end

  def probe_file(path)
    target = File.join(@folder, 'probe.json')
    status = run(PROBE_LIMITS, 'ffprobe', '-v', 'error', '-show_entries', PROBE_ENTRIES, '-of', 'json', *input(path), out: target)
    raise Crm::Ai::MediaError, 'video_unreadable' unless succeeded?(status)

    JSON.parse(File.read(target))
  rescue JSON::ParserError
    raise Crm::Ai::MediaError, 'video_unreadable'
  end

  def streams
    Array(probe['streams'])
  end

  def duration(found = probe)
    value = found.dig('format', 'duration').to_f
    value if value.positive? && value.finite?
  end

  # A recording made by a browser may not say how long it is: a copy of it, without decoding, does.
  def copied_duration
    target = File.join(@folder, 'copy.mkv')
    status = ffmpeg(COPY_LIMITS, *input, '-map', '0:V?', '-map', '0:a?', '-c', 'copy', '-f', 'matroska', target)
    return unless succeeded?(status)

    @path = target
    @format = 'matroska'
    duration(probe_file(target))
  end

  def ffmpeg(limits, *)
    run(limits, 'ffmpeg', '-nostdin', '-v', 'error', '-y', *)
  end

  def run(limits, *command, out: File::NULL)
    left = (@deadline - now).floor
    raise Crm::Ai::MediaError, 'video_unreadable' if left < 1

    Crm::Knowledge::LimitedProcess.new(seconds: [limits[:seconds], left].min, memory: MEMORY, file_size: limits[:file_size])
                                  .run(*command, out: out)
  rescue SystemCallError => e
    Rails.logger.error("CRM AI video: #{command.first} did not run: #{e.class}")
    raise Crm::Ai::MediaError, 'video_unreadable'
  end

  def succeeded?(status)
    status != :timeout && status.success?
  end

  # mp4, 3gp and mov; webm and mkv; avi.
  def detect_format
    head = File.binread(@path, 12).to_s
    return 'mov' if %w[ftyp moov mdat wide free].include?(head.byteslice(4, 4))
    return 'matroska' if head.start_with?("\x1A\x45\xDF\xA3".b)

    'avi' if head.start_with?('RIFF') && head.byteslice(8, 4) == 'AVI '
  end

  def now
    Process.clock_gettime(Process::CLOCK_MONOTONIC)
  end
end
