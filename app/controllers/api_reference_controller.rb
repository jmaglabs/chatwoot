# Public API reference of this installation, in Portuguese: the page and the OpenAPI file it reads.
# Both are the same for everybody: no account, user or token reaches them.
class ApiReferenceController < ActionController::Base # rubocop:disable Rails/ApplicationController
  def show
    @global_config = GlobalConfig.get('LOGO', 'LOGO_DARK', 'LOGO_THUMBNAIL', 'BRAND_NAME', 'INSTALLATION_NAME')
    @config = { brand: brand, documentUrl: api_reference_document_path }
    set_security_headers
    render layout: false
  end

  def document
    json = ApiReference::Document.json(brand: brand, base_url: base_url)
    return unless stale?(etag: json, public: true)

    response.headers['Content-Disposition'] = 'attachment; filename="openapi.json"' if params[:download]
    render json: json
  end

  private

  def brand
    @brand ||= GlobalConfig.get('INSTALLATION_NAME')['INSTALLATION_NAME']
  end

  def base_url
    ENV['FRONTEND_URL'].presence || request.base_url
  end

  # People type an access token in this page: it runs only our own files and talks only to this server.
  def set_security_headers
    @nonce = SecureRandom.base64(16)
    response.headers['Referrer-Policy'] = 'no-referrer'
    return if Rails.env.development? # the Vite dev server is another address

    files = "'self' #{ENV.fetch('ASSET_CDN_HOST', '')}".strip
    response.headers['Content-Security-Policy'] = [
      "default-src 'none'", "script-src #{files} 'nonce-#{@nonce}'", "style-src #{files} 'unsafe-inline'", "font-src #{files} data:",
      "img-src 'self' data: https:", "connect-src 'self'", "base-uri 'none'", "form-action 'none'", "frame-ancestors 'none'"
    ].join('; ')
  end
end
