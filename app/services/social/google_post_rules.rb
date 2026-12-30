# What Google Business takes, as [key of social.publications.errors, values] for each thing to fix. Google does not write the limits
# of the texts in its reference: TEXT and TITLE are the ones of its own screen.
class Social::GooglePostRules
  TEXT = 1_500
  TITLE = 58
  COUPON = 58
  TERMS = 5_000
  # https://developers.google.com/my-business/reference/rest/v4/accounts.locations.media
  PHOTO_SIDE = 250

  # profiles: the ones it goes to.
  pattr_initialize :publication, :profiles

  def problems
    [*connection, *text, *photo, *button, *(event unless post.standard?), *(offer if post.offer?)]
  end

  private

  def post
    @post ||= Social::GooglePost.new(publication)
  end

  def connection
    lost = profiles.reject(&:working?)
    [([:google_disconnected, { titles: lost.map(&:title).join(', ') }] if lost.any?)].compact
  end

  def text
    caption = publication.caption.to_s
    [([:google_text] if post.standard? && caption.blank?),
     ([:caption_long, { network: 'Google', count: TEXT }] if caption.length > TEXT)].compact
  end

  def photo
    files = publication.publication_files.map(&:file)
    return [] if files.empty?
    return [[:google_video]] if post.photo.nil?

    sides = [post.photo.width, post.photo.height].compact
    return [[:google_photo_small, { count: PHOTO_SIDE }]] if sides.any? { |side| side < PHOTO_SIDE }

    too_long?(sides) ? [[:google_photo_long, { count: PHOTO_SIDE }]] : []
  end

  # A photo that is not cut is reduced to MediaUrl::FACEBOOK_SIDE, which leaves a very long one too narrow.
  def too_long?(sides)
    return false if sides.empty? || Social::Publishing::MediaUrl::CUTS.key?(publication.image_format)

    reduction = [Social::Publishing::MediaUrl::FACEBOOK_SIDE.fdiv(sides.max), 1].min
    (sides.min * reduction).round < PHOTO_SIDE
  end

  def button
    return [] if post.action.nil? || post.action == Social::GooglePost::CALL

    web?(post.action_url) ? [] : [[:google_button_link]]
  end

  def event
    [([:google_title] if post.title.blank?), ([:google_title_long, { count: TITLE }] if post.title.to_s.length > TITLE), *dates].compact
  end

  def dates
    starts, ends = [post.starts_at, post.ends_at].map { |text| Social::GooglePost.time(text) }
    return [[:google_dates]] if starts.nil? || ends.nil?
    return [[:google_dates_order]] if ends <= starts

    Social::GooglePost.time(goes_out_at.strftime('%Y-%m-%dT%H:%M')) >= ends ? [[:google_dates_past]] : []
  end

  # On the clock of the account.
  def goes_out_at
    (publication.scheduled_at || Time.current).in_time_zone(SocialPresenter.timezone(publication.account))
  end

  def offer
    [([:google_coupon_long, { count: COUPON }] if post.coupon.to_s.length > COUPON),
     ([:google_terms_long, { count: TERMS }] if post.terms.to_s.length > TERMS),
     ([:google_redeem_link] if post.redeem_url && !web?(post.redeem_url))].compact
  end

  def web?(address)
    Social::PublicationRules.web_address?(address)
  end
end
