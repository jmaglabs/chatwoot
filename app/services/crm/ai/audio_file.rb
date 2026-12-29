# One audio ready for transcription: its real format, seen in the bytes and not in
# the name, and how long it is (Crm::Ai::AudioDuration). Raises Crm::Ai::MediaError
# when it passes the limits or is not an audio we can send.
#
# The limits are ours, below the ones of the providers: OpenAI takes 25 MB per
# file and Gemini 20 MB per request, already encoded (a third bigger).
class Crm::Ai::AudioFile
  MAX_BYTES = 14.megabytes
  MAX_SECONDS = 10.minutes.to_i
  # For the few files that do not say how long they are: about 32 kbps, a voice message.
  BYTES_PER_SECOND = 4_000

  attr_reader :bytes, :format

  # Also asked before the file is downloaded.
  def self.check_size!(size)
    raise Crm::Ai::MediaError, 'audio_too_big' if size.to_i > MAX_BYTES
  end

  # max_seconds: more than a voice message, for the recording of a call (Crm::Ai::CallText).
  def initialize(bytes, max_seconds: MAX_SECONDS)
    @max_seconds = max_seconds
    @bytes = bytes.to_s.b
    raise Crm::Ai::MediaError, 'audio_unreadable' if @bytes.empty?

    self.class.check_size!(@bytes.bytesize)
    @format = detect_format
    raise Crm::Ai::MediaError, 'audio_format' if @format.nil?
    raise Crm::Ai::MediaError, 'audio_too_long' if measured_seconds.to_f > max_seconds
  end

  def seconds
    measured_seconds || (bytes.bytesize.to_f / BYTES_PER_SECOND).clamp(1, max_seconds)
  end

  # Yields the path of a temporary copy, named after the format: the providers look at the extension.
  def with_path
    Tempfile.create(['audio', ".#{format}"], binmode: true) do |file|
      file.write(bytes)
      file.flush
      yield file.path
    end
  end

  private

  attr_reader :max_seconds

  def measured_seconds
    return @measured_seconds if defined?(@measured_seconds)

    @measured_seconds = Crm::Ai::AudioDuration.new(bytes, format).seconds
  end

  def detect_format
    return 'ogg' if bytes.start_with?('OggS')
    return 'flac' if bytes.start_with?('fLaC')
    return 'wav' if bytes.start_with?('RIFF') && bytes.byteslice(8, 4) == 'WAVE'
    return 'm4a' if bytes.byteslice(4, 4) == 'ftyp'
    return 'webm' if bytes.start_with?("\x1A\x45\xDF\xA3".b)

    mpeg_format
  end

  # 11 bits on, then the layer: 0 is the AAC of ADTS, 1 is the third layer (MP3).
  def mpeg_format
    return 'mp3' if bytes.start_with?('ID3')

    first, second = bytes.byteslice(0, 2).bytes
    return unless first == 0xFF && second && second >= 0xE0

    { 0 => 'aac', 1 => 'mp3' }[(second >> 1) & 3]
  end
end
