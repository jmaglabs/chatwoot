# What Instagram, Facebook and Google Business (Social::GooglePostRules) take, checked before a post is scheduled or sent. Drafts are free.
# https://developers.facebook.com/docs/instagram-platform/instagram-graph-api/reference/ig-user/media
# https://developers.facebook.com/docs/graph-api/reference/page/feed
class Social::PublicationRules < ActiveModel::Validator
  INSTAGRAM_CAPTION = 2_200
  FACEBOOK_CAPTION = 63_206
  HASHTAGS = 30
  MENTIONS = 20
  INSTAGRAM_VIDEO = ((3.seconds)..(15.minutes))

  def self.web_address?(text)
    address = URI.parse(text.to_s)
    address.is_a?(URI::HTTP) && address.host.present?
  rescue URI::InvalidURIError
    false
  end

  def validate(publication)
    @publication = publication
    @files = publication.publication_files.map(&:file)
    return add(:no_network) if publication.targets.empty?

    publication.story? ? check_story : check_post
  end

  private

  attr_reader :publication, :files

  def check_post
    check_files
    check_link
    check_instagram if publication.targets.any?(&:instagram?)
    check_facebook if publication.targets.any?(&:facebook?)
    check_google if publication.targets.any?(&:google?)
  end

  def check_story
    return publication.errors.add(:base, I18n.t('social.stories.errors.one_file')) unless files.one?

    networks = publication.targets.map(&:network)
    Social::Stories::Fit.new(files.first, networks).texts.each { |text| publication.errors.add(:base, text) }
  end

  def check_files
    add(:too_many_files, count: SocialPublication::MAX_FILES) if files.size > SocialPublication::MAX_FILES
  end

  def check_link
    return if publication.link.blank?

    add(:link_invalid) unless self.class.web_address?(publication.link)
    add(:link_with_files) if files.any?
  end

  def check_instagram
    add(:instagram_file) if files.empty?
    add(:instagram_link) if publication.link.present?
    add(:instagram_video) if durations.any? { |duration| !INSTAGRAM_VIDEO.cover?(duration) }
    check_instagram_caption
  end

  def check_instagram_caption
    add(:caption_long, network: 'Instagram', count: INSTAGRAM_CAPTION) if caption.length > INSTAGRAM_CAPTION
    add(:hashtags, count: HASHTAGS) if caption.scan(/#[[:word:]]/).size > HASHTAGS
    add(:mentions, count: MENTIONS) if caption.scan(/(?<![[:word:]])@[[:word:]]/).size > MENTIONS
  end

  def check_facebook
    add(:empty) if [files, caption, publication.link].all?(&:blank?)
    add(:facebook_video) if files.many? && !files.all?(&:image?)
    add(:caption_long, network: 'Facebook', count: FACEBOOK_CAPTION) if caption.length > FACEBOOK_CAPTION
  end

  # The dates of an event and the coupon of an offer only exist on Google.
  def check_google
    profiles = publication.targets.select(&:google?).map(&:google_business_profile)
    add(:google_only) if !Social::GooglePost.new(publication).standard? && !publication.targets.all?(&:google?)
    Social::GooglePostRules.new(publication, profiles).problems.each { |reason, values| add(reason, **values.to_h) }
  end

  def caption
    publication.caption.to_s
  end

  # Unknown when the browser could not read the video: then the network tells.
  def durations
    files.reject(&:image?).filter_map { |file| file.duration_ms&.fdiv(1000)&.seconds }
  end

  def add(reason, **values)
    publication.errors.add(:base, I18n.t("social.publications.errors.#{reason}", **values))
  end
end
