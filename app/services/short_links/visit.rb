# What a request for a short link tells: whether it is a person opening it, the kind of device and
# the site it came from. Nothing that identifies the person is read: no IP address, no cookie.
#
# Reading a request never stops a link from opening: what cannot be read is not a person opening it.
class ShortLinks::Visit
  # What reads a link without being a person opening it: the previews of chat apps and social
  # networks, monitors and command line tools. The search robots are known by the browser gem.
  READERS = Regexp.union(
    %r{whatsapp|telegrambot|slackbot|slack-imgproxy|discordbot|skypeuripreview|twitterbot|linkedinbot|pinterestbot|pinterest/0}i,
    /facebookexternalhit|facebot|meta-external|vkshare|preview|crawler|spider|scrapy|headless|phantomjs|lighthouse/i,
    /\A(?:curl|wget|python|ruby|java|go-http-client|okhttp|axios|node|undici|postman|insomnia|libwww|php|guzzle|httpie|apache-httpclient)/i
  )
  # A browser loading a page ahead, before anyone asks for it.
  AHEAD = %w[HTTP_SEC_PURPOSE HTTP_PURPOSE HTTP_X_PURPOSE HTTP_X_MOZ].freeze
  MAX_HOST = 100

  def initialize(request)
    @request = request
    @agent = request.user_agent.to_s
  end

  def counts?
    @request.get? && !@request.head? && agent_read? && !ahead? && !reader?
  rescue StandardError => e
    Rails.logger.warn("Short link visit not read (#{e.class.name})")
    false
  end

  def device
    device = browser.device
    return 'tablet' if device.tablet?
    return 'mobile' if device.mobile?

    platform = browser.platform
    platform.windows? || platform.mac? || platform.linux? || platform.chrome_os? ? 'desktop' : 'other'
  end

  # The site where the link was, without "www.". nil when the browser does not tell, as the apps do.
  def referrer_host
    host = URI.parse(@request.referer.to_s).host.to_s.downcase.delete_prefix('www.')
    host if host.present? && host.length <= MAX_HOST && host.match?(ShortLinks::HOST) && !ShortLinks.host?(host)
  rescue URI::InvalidURIError
    nil
  end

  # The click ids of the ad platforms that came in the address (ShortLink::CLICK_IDS).
  def click_ids
    @request.query_parameters.slice(*ShortLink::CLICK_IDS)
  end

  private

  # The browser gem refuses a name as long as its limit, which is many times the longest one a
  # browser has. Such a name, like no name at all, is not of a person opening the link.
  def agent_read?
    @agent.present? && @agent.bytesize < Browser.user_agent_size_limit
  end

  def browser
    @browser ||= Browser.new(agent_read? ? @agent : '')
  end

  def reader?
    @agent.match?(READERS) || browser.bot?
  end

  def ahead?
    AHEAD.any? { |header| @request.get_header(header).to_s.match?(/prefetch|prerender|preview/i) }
  end
end
