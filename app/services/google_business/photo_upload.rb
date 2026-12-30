# Sends a photo of the "Biblioteca" to a profile. Google downloads it from an address that lasts one day.
# https://developers.google.com/my-business/reference/rest/v4/accounts.locations.media
class GoogleBusiness::PhotoUpload
  CATEGORIES = %w[cover profile exterior interior product at_work food_and_drink menu common_area rooms teams additional].freeze
  # There is one of each, and it takes the place of the one that is there. Without the smallest size of the others.
  ONLY_ONE = %w[cover profile].freeze
  SIDE = 250

  pattr_initialize :file, :category

  # The fields of GoogleBusiness::Client#add_photo.
  def payload
    refuse(:photo_category) unless CATEGORIES.include?(category)
    refuse(:photo_only) unless file.image?
    check_size unless ONLY_ONE.include?(category)

    { category: category.upcase, source_url: source_url }
  end

  private

  def check_size
    refuse(:photo_small) if [file.width, file.height].compact.any? { |side| side < SIDE }

    side = Social::Publishing::MediaUrl.smallest_side(file)
    refuse(:photo_long) if side && side < SIDE
  end

  # The storage has errors of its own, and nothing went to Google yet.
  def source_url
    Social::Publishing::MediaUrl.new(file, nil, instagram: false).perform
  rescue Social::Publishing::Failure
    refuse(:photo_missing)
  rescue StandardError => e
    ChatwootExceptionTracker.new(e, account: file.account).capture_exception
    refuse(:photo_unprepared)
  end

  def refuse(reason)
    raise GoogleBusiness::Error, reason
  end
end
