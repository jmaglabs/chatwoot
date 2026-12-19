# How many seconds an audio lasts, read from the bytes of the file: the server has
# no audio program. nil when the file does not say. The file comes from the
# customer: what searches in it must stop at its end.
class Crm::Ai::AudioDuration
  OPUS_RATE = 48_000
  # kbps of MPEG layer III: version 1, then versions 2 and 2.5.
  MP3_BITRATES = [
    [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320],
    [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]
  ].freeze
  MP3_FRAME = /\xFF[\xE0-\xFF]/n
  MP3_RATES = { 3 => [44_100, 48_000, 32_000], 2 => [22_050, 24_000, 16_000], 0 => [11_025, 12_000, 8_000] }.freeze
  AAC_RATES = [96_000, 88_200, 64_000, 48_000, 44_100, 32_000, 24_000, 22_050, 16_000, 12_000, 11_025, 8_000, 7_350].freeze
  AAC_FRAME_SAMPLES = 1_024
  WEBM_CLUSTER = "\x1F\x43\xB6\x75".b.freeze
  WEBM_TIME = "\xE7".b.freeze
  WEBM_DURATION = "\x44\x89".b.freeze
  WEBM_HEADER_BYTES = 4_096

  def initialize(bytes, format)
    @bytes = bytes
    @format = format
  end

  def seconds
    value = send(@format)
    value.to_f if value&.positive? && value.to_f.finite?
  rescue NoMethodError, TypeError, ZeroDivisionError, RangeError
    # A file cut in the middle of what is read here.
    nil
  end

  private

  def number(offset, size, type)
    @bytes.byteslice(offset, size).unpack1(type)
  end

  # The last page carries the position where the audio ends.
  def ogg
    last_page = @bytes.rindex('OggS')
    number(last_page + 6, 8, 'q<').to_f / ogg_rate
  end

  def ogg_rate
    return OPUS_RATE if @bytes.byteslice(0, 200).include?('OpusHead')

    number(@bytes.index("\x01vorbis".b) + 12, 4, 'L<')
  end

  def wav
    format_chunk = @bytes.index('fmt ')
    data_chunk = @bytes.index('data', format_chunk)
    (@bytes.bytesize - data_chunk - 8).to_f / number(format_chunk + 16, 4, 'L<')
  end

  def flac
    packed = number(18, 8, 'Q>')
    (packed & ((1 << 36) - 1)).to_f / (packed >> 44)
  end

  def m4a
    start = @bytes.index('mvhd') + 4
    return number(start + 24, 8, 'Q>').to_f / number(start + 20, 4, 'N') if number(start, 1, 'C') == 1

    number(start + 16, 4, 'N').to_f / number(start + 12, 4, 'N')
  end

  def aac
    offset = 0
    frames = 0
    while offset + 7 <= @bytes.bytesize && @bytes.getbyte(offset) == 0xFF
      size = ((@bytes.getbyte(offset + 3) & 3) << 11) | (@bytes.getbyte(offset + 4) << 3) | (@bytes.getbyte(offset + 5) >> 5)
      break if size < 7

      offset += size
      frames += 1
    end
    frames.to_f * AAC_FRAME_SAMPLES / AAC_RATES[(@bytes.getbyte(2) >> 2) & 15]
  end

  # With a variable bitrate the first frame says how many there are.
  def mp3
    start = mp3_start
    version = (@bytes.getbyte(start + 1) >> 3) & 3
    rate = MP3_RATES[version][(@bytes.getbyte(start + 2) >> 2) & 3]
    frames = mp3_frames(start)
    return frames.to_f * (version == 3 ? 1_152 : 576) / rate if frames

    bitrate = MP3_BITRATES[version == 3 ? 0 : 1][@bytes.getbyte(start + 2) >> 4]
    (@bytes.bytesize - start) * 8.0 / (bitrate * 1_000)
  end

  def mp3_start
    tag = @bytes.start_with?('ID3') ? @bytes.byteslice(6, 4).bytes.reduce(0) { |sum, byte| (sum << 7) | byte } + 10 : 0
    @bytes.index(MP3_FRAME, tag)
  end

  def mp3_frames(start)
    mark = @bytes.byteslice(start, 200).index(/Xing|Info/n)
    return if mark.nil? || number(start + mark + 4, 4, 'N').even?

    number(start + mark + 8, 4, 'N')
  end

  # In milliseconds, which every recorder uses. A live recording has no duration: its last block says when it starts.
  def webm
    mark = @bytes.byteslice(0, WEBM_HEADER_BYTES).index(WEBM_DURATION)
    if mark
      size = @bytes.getbyte(mark + 2) & 15
      return number(mark + 3, size, size == 8 ? 'G' : 'g') / 1_000
    end

    time = @bytes.index(WEBM_TIME, @bytes.rindex(WEBM_CLUSTER))
    size = @bytes.getbyte(time + 1) & 15
    @bytes.byteslice(time + 2, size).bytes.reduce(0) { |sum, byte| (sum << 8) | byte } / 1_000.0
  end
end
