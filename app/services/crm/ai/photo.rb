# One photo of the customer as it goes to the model: a JPEG of at most MAX_SIDE
# pixels, which every provider takes and which costs little. The format is seen in
# the bytes. Raises Crm::Ai::MediaError when the photo cannot be read.
class Crm::Ai::Photo
  MAX_BYTES = 15.megabytes
  MAX_PIXELS = 100_000_000
  MAX_SIDE = 1_568
  QUALITY = 85
  # For the estimate of a call only; the cost comes from what the provider counted.
  # Anthropic counts blocks of 28 pixels; the others count about the same or less.
  BLOCK = 28
  MARGIN = 1.5

  attr_reader :bytes, :width, :height

  # Also asked before the file is downloaded.
  def self.check_size!(size)
    raise Crm::Ai::MediaError, 'photo_too_big' if size.to_i > MAX_BYTES
  end

  def self.from(original)
    new(original).tap(&:shrink!)
  end

  # A photo that already went through `from`.
  def self.ready(bytes)
    new(bytes).tap(&:measure!)
  end

  def initialize(bytes)
    @bytes = bytes.to_s.b
    raise Crm::Ai::MediaError, 'photo_unreadable' if @bytes.empty?

    self.class.check_size!(@bytes.bytesize)
    raise Crm::Ai::MediaError, 'photo_format' unless known_format?
  end

  def shrink!
    reading do |original|
      raise Crm::Ai::MediaError, 'photo_too_big' if original.width * original.height > MAX_PIXELS

      image = Vips::Image.thumbnail_buffer(bytes, MAX_SIDE, height: MAX_SIDE, size: :down)
      image = image.flatten(background: 255) if image.has_alpha?
      @bytes = image.jpegsave_buffer(Q: QUALITY, strip: true)
      @width = image.width
      @height = image.height
    end
  end

  def measure!
    reading do |image|
      @width = image.width
      @height = image.height
    end
  end

  def attachment
    RubyLLM::Attachment.new(StringIO.new(bytes), filename: 'photo.jpg')
  end

  def estimated_tokens
    ((width.to_f / BLOCK).ceil * (height.to_f / BLOCK).ceil * MARGIN).ceil
  end

  private

  def known_format?
    bytes.start_with?("\xFF\xD8\xFF".b, "\x89PNG".b, 'GIF8') || (bytes.start_with?('RIFF') && bytes.byteslice(8, 4) == 'WEBP')
  end

  def reading
    require 'vips'
    yield Vips::Image.new_from_buffer(bytes, '')
  rescue Vips::Error => e
    Rails.logger.warn("CRM AI photo not read: #{e.class}")
    raise Crm::Ai::MediaError, 'photo_unreadable'
  end
end
