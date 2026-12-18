# Public page of a tracked link (CrmAdLink), where a Google ad lands.
#
# GET  /l/:slug -> the page; writes nothing
# POST /l/:slug -> the button: keeps the click and opens WhatsApp. A POST, so
#      that robots and previews that follow links do not count as clicks.
class AdLinksController < ActionController::Base # rubocop:disable Rails/ApplicationController
  # No session and no login here: there is nothing to forge.
  skip_forgery_protection
  before_action :set_headers
  before_action :fetch_link
  around_action :use_account_locale

  def show
    render layout: false, status: @link ? :ok : :not_found
  end

  def create
    return render(:show, layout: false, status: :not_found) if @link.nil?

    click = CrmAdLinkClick.record!(@link, params)
    redirect_to @link.whatsapp_url(click.code), status: :see_other, allow_other_host: true
  end

  private

  def fetch_link
    @link = CrmAdLink.find_open(params[:slug])
  end

  def use_account_locale(&)
    I18n.with_locale(@link&.account&.locale || I18n.default_locale, &)
  end

  # The click ids are in the address: keep them out of referrers and caches.
  def set_headers
    response.headers['Referrer-Policy'] = 'no-referrer'
    response.headers['X-Robots-Tag'] = 'noindex, nofollow'
    response.headers['Cache-Control'] = 'no-store'
  end
end
