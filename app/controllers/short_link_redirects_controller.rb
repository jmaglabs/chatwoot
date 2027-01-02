# Opens a short link (ShortLink) on the address of the short links. Only ShortLinks::HostGate
# leads here (config/routes.rb): these paths do not exist on the address of the panel.
#
# GET /:slug -> goes to the destination and counts the opening. A 302 that nobody keeps, so the
#      destination can change later and every opening is counted. A link that ended (turned off,
#      expired, or with all the clicks of its limit used) answers 410.
# GET /      -> there is nothing to open: the "not found" page
class ShortLinkRedirectsController < ActionController::Base # rubocop:disable Rails/ApplicationController
  PAGE_TEXT = 'short_links.pages.not_found.title'.freeze
  # The pages bring everything they show: no script, no image, no font from anywhere.
  PAGE_POLICY = "default-src 'none'; style-src 'unsafe-inline'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'".freeze
  MAX_LANGUAGES = 5

  # No session and no login here: there is nothing to forge.
  skip_forgery_protection
  before_action :set_headers

  def index
    page(:not_found)
  end

  def show
    slug = params[:slug].to_s
    link = ShortLink.find_by(slug: slug)
    return page(ShortLinkRetiredSlug.exists?(slug: slug) ? :gone : :not_found) if link.nil?
    return page(:gone, link.account) unless link.open?

    visit = ShortLinks::Visit.new(request)
    opens = ShortLinkClick.record(link, visit)
    return page(opens.nil? ? :service_unavailable : :gone, link.account) unless opens

    redirect_to link.target_url(visit.click_ids), status: :found, allow_other_host: true
  end

  private

  def set_headers
    response.headers['X-Robots-Tag'] = 'noindex, nofollow'
    response.headers['Cache-Control'] = 'no-store'
  end

  def page(kind, account = nil)
    @kind = kind
    response.headers['Content-Security-Policy'] = PAGE_POLICY
    I18n.with_locale(page_locale(account)) { render :page, layout: false, formats: [:html], status: kind }
  end

  # The language of the account of the link; without a link, the one the browser asks for.
  def page_locale(account)
    written = I18n.available_locales.select { |locale| I18n.exists?(PAGE_TEXT, locale, fallback: false) }
    [account&.locale, *browser_languages].compact_blank.each do |name|
      found = locale_for(name.to_s.tr('-', '_').downcase, written)
      return found if found
    end
    written.include?(I18n.default_locale) ? I18n.default_locale : :en
  end

  # The same language and country, or at least the same language.
  def locale_for(name, written)
    written.find { |locale| locale.to_s.downcase == name } ||
      written.find { |locale| locale.to_s.downcase.split('_').first == name.split('_').first }
  end

  def browser_languages
    request.headers['Accept-Language'].to_s.split(',').first(MAX_LANGUAGES).map { |part| part.split(';').first.to_s.strip }
  end
end
