# A post as Google gives it, in the words of Social::GooglePost.
class GoogleBusinessPostPresenter
  # A state that Google may create tomorrow goes without label.
  STATES = %w[live processing rejected scheduled recurring].freeze

  pattr_initialize :post

  def payload
    {
      name: post['name'], topic: post['topicType'].to_s.downcase.presence, text: post['summary'], state: known(post['state'], STATES),
      created_at: time(post['createTime']), scheduled_at: time(post['scheduledTime']), permalink: web(post['searchUrl']), photo_url: photo_url,
      **button, **event, **offer
    }
  end

  private

  def button
    action, url = post['callToAction'].to_h.values_at('actionType', 'url')
    { action: known(action, Social::GooglePost::ACTIONS), action_url: web(url) }
  end

  def event
    { title: post.dig('event', 'title'), starts_at: moment('start'), ends_at: moment('end') }
  end

  def offer
    coupon, url, terms = post['offer'].to_h.values_at('couponCode', 'redeemOnlineUrl', 'termsConditions')
    { coupon: coupon, redeem_url: web(url), terms: terms }
  end

  def known(value, list)
    value.to_s.downcase.presence_in(list)
  end

  def time(text)
    Time.zone.parse(text.to_s)&.to_i
  rescue ArgumentError
    nil
  end

  # What came from outside becomes a link only when it is one.
  def web(address)
    address if Social::PublicationRules.web_address?(address)
  end

  def photo_url
    web(Array(post['media']).grep(Hash).find { |media| media['mediaFormat'] == 'PHOTO' }&.dig('googleUrl'))
  end

  # On the clock of the business: "2026-12-30T14:30", or only the day when there is no time.
  def moment(edge)
    schedule = post.dig('event', 'schedule').to_h
    day = schedule["#{edge}Date"].to_h.values_at('year', 'month', 'day')
    return if day.any?(&:blank?)

    time = schedule["#{edge}Time"]
    format('%<year>04d-%<month>02d-%<day>02d', year: day[0], month: day[1], day: day[2]) +
      (time ? format('T%<hours>02d:%<minutes>02d', hours: time['hours'].to_i, minutes: time['minutes'].to_i) : '')
  end
end
