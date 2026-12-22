# Reads the public page of a lead's site for the Qualificador: the title, the
# description and the start of the visible text. Only the address the lead
# has (one page, no links followed), through SafeFetch: no private or local
# addresses, short timeouts and at most MAX_BYTES of HTML.
#
#   Crm::AiTeam::Qualifier::Site.read('clinica.example')
#   # => { url: 'https://clinica.example', title: '...', description: '...', text: '...' } or nil
module Crm::AiTeam::Qualifier::Site
  MAX_BYTES = 1.megabyte
  MAX_TEXT = 3000
  OPEN_TIMEOUT = 3
  READ_TIMEOUT = 5
  HIDDEN = 'script, style, noscript, svg, template, iframe'.freeze

  module_function

  def read(website)
    url = url_of(website)
    return if url.nil?

    body = nil
    SafeFetch.fetch(url, max_bytes: MAX_BYTES, open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT,
                         allowed_content_type_prefixes: ['text/html'], allowed_content_types: ['application/xhtml+xml']) do |result|
      body = result.tempfile.read
    end
    page_of(url, body)
  rescue SafeFetch::Error, ArgumentError => e
    Rails.logger.info "[AiTeam::Qualifier] site not read: #{e.class.name}"
    nil
  end

  # "clinica.example" and "http://..." become an address; anything else (an email, a path) is nil.
  def url_of(website)
    text = website.to_s.strip
    return if text.blank? || text.length > 500 || text.include?('@')

    text = "https://#{text}" unless text.match?(%r{\Ahttps?://}i)
    host = URI.parse(text).host.to_s
    text if host.include?('.')
  rescue URI::InvalidURIError
    nil
  end

  def page_of(url, body)
    return if body.blank?

    doc = Nokogiri::HTML(clean(body))
    description = doc.at_css('meta[name="description"], meta[property="og:description"]')&.[]('content')
    doc.css(HIDDEN).remove
    { url: url, title: squish(doc.at_xpath('//title')&.text, 200), description: squish(description, 500),
      text: squish(body_text(doc), MAX_TEXT) }
  end

  # The words of the page, one space between the pieces of text ("Bem-vindo Implantes").
  def body_text(doc)
    body = doc.at_css('body')
    body&.xpath('.//text()')&.map(&:text)&.join(' ')
  end

  def clean(body)
    body.to_s.dup.force_encoding(Encoding::UTF_8).scrub('')
  end

  def squish(text, limit)
    text.to_s.squish.first(limit).presence
  end
end
