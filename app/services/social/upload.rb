# Checks a photo or a video sent to the "Biblioteca" before it is stored. The type is seen in the bytes, not in what the
# browser says; the size and the duration of a video are what the browser measured, as there is no video reader here.
#
#   upload = Social::Upload.new(params[:file], width: 1080, height: 1920, duration_ms: 12_000)
#   upload.error                             # => nil, or the reason, such as :file_type
#   upload.save(account, user, collections)  # => SocialMediaFile
class Social::Upload
  IMAGE_TYPES = %w[image/jpeg image/png image/webp].freeze
  VIDEO_TYPES = %w[video/mp4 video/quicktime].freeze
  MAX_IMAGE_SIZE = 30.megabytes
  MAX_VIDEO_SIZE = 100.megabytes
  MAX_PIXELS = 100_000_000
  MAX_MEASURE = 100_000_000
  # Orientations of EXIF that turn the photo on its side.
  SIDEWAYS = (5..8)

  # The installation limits every upload.
  def self.max_video_size
    [GlobalConfigService.load('MAXIMUM_FILE_UPLOAD_SIZE', 40).to_i.megabytes, MAX_VIDEO_SIZE].select(&:positive?).min
  end

  def self.max_image_size
    [max_video_size, MAX_IMAGE_SIZE].min
  end

  def self.limits
    { image: max_image_size, video: max_video_size }
  end

  def initialize(upload, measures = {})
    @upload = upload
    @measures = measures
  end

  def error
    return :file_missing unless @upload.respond_to?(:tempfile) && @upload.size.to_i.positive?
    return :file_type if kind.nil?
    return :"#{kind}_big" if @upload.size > max_size

    :image_unreadable if image? && image_size.nil?
  end

  def error_text
    reason = error
    I18n.t("social.library.errors.#{reason}", max: (max_size / 1.megabyte if reason.end_with?('_big')))
  end

  def save(account, user, collections = [])
    file = account.social_media_files.new(name: name, kind: kind, byte_size: @upload.size, created_by: user, collections: collections, **measured)
    # Without the background analysis: it would download the whole file again.
    blob = ActiveStorage::Blob.create_and_upload!(io: @upload.tempfile, filename: name, content_type: content_type, identify: false,
                                                  metadata: { analyzed: true })
    file.file.attach(blob)
    file.save!
    file
  rescue StandardError
    blob&.purge_later
    raise
  end

  private

  def content_type
    @content_type ||= Marcel::MimeType.for(@upload.tempfile)
  end

  def kind
    return SocialMediaFile::IMAGE if IMAGE_TYPES.include?(content_type)

    SocialMediaFile::VIDEO if VIDEO_TYPES.include?(content_type)
  end

  def image?
    kind == SocialMediaFile::IMAGE
  end

  def max_size
    self.class.limits.fetch(kind.to_sym)
  end

  # Without control and invisible characters.
  def name
    base = File.basename(@upload.original_filename.to_s.scrub('').tr('\\', '/')).gsub(/[\p{Cntrl}\p{Cf}]/, '').strip
    base.last(200).presence || kind
  end

  def measured
    return { width: image_size.first, height: image_size.last } if image?

    %i[width height duration_ms].index_with { |key| @measures[key].to_i.clamp(0, MAX_MEASURE).nonzero? }
  end

  def image_size
    @image_size ||= read_image_size
  end

  def read_image_size
    require 'vips'
    image = Vips::Image.new_from_file(@upload.tempfile.path)
    return if image.width * image.height > MAX_PIXELS

    sideways = image.get_typeof('orientation').positive? && SIDEWAYS.cover?(image.get('orientation'))
    sideways ? [image.height, image.width] : [image.width, image.height]
  rescue Vips::Error => e
    Rails.logger.warn("[Social] photo not read: #{e.class}")
    nil
  end
end
