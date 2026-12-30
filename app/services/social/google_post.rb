# What only a post to Google Business has, kept in SocialPublication#google_post: the kind, the button, the title and the dates
# of an event or an offer, and the coupon. The text and the photo are the ones of the publication.
# https://developers.google.com/my-business/reference/rest/v4/accounts.locations.localPosts
class Social::GooglePost
  STANDARD = 'standard'.freeze
  EVENT = 'event'.freeze
  OFFER = 'offer'.freeze
  TOPICS = [STANDARD, EVENT, OFFER].freeze
  CALL = 'call'.freeze
  ACTIONS = ['book', 'order', 'shop', 'learn_more', 'sign_up', CALL].freeze
  # The dates are the ones of the business, as the person typed them: "2026-12-30T14:30".
  FIELDS = %i[topic action action_url title starts_at ends_at coupon redeem_url terms].freeze
  # Only so that a draft does not keep anything without end; Social::GooglePostRules says what Google takes.
  LONGEST = 5_000

  MOMENT = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}\z/

  # Only the known fields that have something, and dates that exist. The database takes no null character.
  def self.clean(values)
    fields = (values.presence || {}).to_h.stringify_keys.slice(*FIELDS.map(&:to_s))
    fields = fields.transform_values { |value| value.to_s.delete("\0").strip.first(LONGEST) }.compact_blank
    fields.select { |field, value| known?(field, value) }
  end

  def self.known?(field, value)
    case field
    when 'topic' then TOPICS.include?(value)
    when 'action' then ACTIONS.include?(value)
    when 'starts_at', 'ends_at' then time(value).present?
    else true
    end
  end
  private_class_method :known?

  # A real day and time, without a timezone; nil otherwise.
  def self.time(text)
    DateTime.strptime(text, '%Y-%m-%dT%H:%M') if MOMENT.match?(text.to_s)
  rescue Date::Error
    nil
  end

  pattr_initialize :publication

  FIELDS.excluding(:topic, :action, :action_url).each { |field| define_method(field) { values[field.to_s] } }

  def topic
    values['topic'] || STANDARD
  end

  def standard?
    topic == STANDARD
  end

  def offer?
    topic == OFFER
  end

  # Google shows no button of ours in an offer. A post with a link, made for Facebook too, gets a button to it.
  def action
    return if offer?

    values['action'] || ('learn_more' if publication.link.present?)
  end

  # The button to call uses the number of the profile.
  def action_url
    return if action == CALL

    values['action_url'] || (publication.link.presence unless values['action'])
  end

  # Google takes one photo: the first one.
  def photo
    @photo ||= publication.publication_files.map(&:file).find(&:image?)
  end

  # photo_url: where Google downloads the photo from.
  def payload(photo_url: nil)
    {
      languageCode: publication.account.locale.to_s.tr('_', '-').presence, summary: publication.caption.to_s.strip, topicType: topic.upcase,
      callToAction: ({ actionType: action.upcase, url: action_url }.compact if action), event: event, offer: (offer if offer?),
      media: ([{ mediaFormat: 'PHOTO', sourceUrl: photo_url }] if photo_url)
    }.compact_blank
  end

  # Whether this one of Google is the same post. A post has no number of ours there.
  def same?(post)
    [post['topicType'].to_s.downcase, post['summary'].to_s.squish, post.dig('event', 'title').to_s.squish] ==
      [topic, publication.caption.to_s.squish, (standard? ? '' : title.to_s.squish)]
  end

  private

  def values
    publication.google_post
  end

  def event
    return if standard?

    starts, ends = [starts_at, ends_at].map { |text| self.class.time(text) }
    { title: title, schedule: { startDate: date(starts), startTime: time(starts), endDate: date(ends), endTime: time(ends) } }
  end

  def date(time)
    { year: time.year, month: time.month, day: time.day }
  end

  def time(time)
    { hours: time.hour, minutes: time.minute }
  end

  def offer
    { couponCode: coupon, redeemOnlineUrl: redeem_url, termsConditions: terms }.compact
  end
end
