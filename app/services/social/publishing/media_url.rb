# The address where the network fetches a file. Photos go as JPEG, the only format Instagram takes, cut as the person chose;
# without a choice, Instagram gets the nearest shape it accepts (from 4:5 to 1.91:1).
class Social::Publishing::MediaUrl
  EXPIRES_IN = 1.day
  CUTS = { 'square' => [1080, 1080], 'portrait' => [1080, 1350] }.freeze
  # The screen of a phone, where the stories go.
  STORY = [1080, 1920].freeze
  TALL = [1080, 1350].freeze
  WIDE = [1080, 566].freeze
  RATIOS = (0.8..1.91)
  INSTAGRAM_SIDE = 1440
  FACEBOOK_SIDE = 2048
  WHITE = [255, 255, 255].freeze
  BLACK = [0, 0, 0].freeze

  pattr_initialize :file, :image_format, [:instagram!]

  # The smallest side of a photo that goes without a cut: a very long one gets narrow when it is reduced.
  def self.smallest_side(file)
    sides = [file.width, file.height].compact
    (sides.min * [FACEBOOK_SIDE.fdiv(sides.max), 1].min).round if sides.any?
  end

  def perform
    ActiveStorage::Current.url_options = Rails.application.routes.default_url_options if ActiveStorage::Current.url_options.blank?
    stored = file.image? ? photo.processed : file.file.blob
    stored.url(expires_in: EXPIRES_IN)
  rescue ActiveStorage::FileNotFoundError => e
    raise Social::Publishing::Failure.new('file_missing', e.class.name)
  end

  private

  def photo
    return variant(resize_and_pad: [*STORY, { extend: :black }]) if image_format == 'whole'
    return variant(resize_to_fill: STORY) if image_format == 'fill'

    cut ? variant(resize_to_fill: cut) : variant(resize_to_limit: [side, side])
  end

  def variant(size)
    file.file.variant(**size, format: :jpeg, saver: { quality: 90, background: background })
  end

  # What shows through a transparent photo, and the bars of a story.
  def background
    SocialPublication::STORY_FORMATS.include?(image_format) ? BLACK : WHITE
  end

  def side
    instagram ? INSTAGRAM_SIDE : FACEBOOK_SIDE
  end

  def cut
    return CUTS[image_format] if CUTS.key?(image_format) || !instagram

    ratio = file.width.fdiv(file.height)
    return if RATIOS.cover?(ratio)

    ratio < RATIOS.min ? TALL : WIDE
  end
end
