# JMAG Labs fork: what Super Admin > Google shows for each use of the one Google app of the installation.
module SuperAdmin::GoogleSettingsHelper
  LIBRARY = 'https://console.cloud.google.com/apis/library'.freeze

  # Name in super_admin.google.modules => icon, return address and links of the page.
  def google_modules
    {
      'login' => { icon: 'i-lucide-log-in', url: Google::SignIn.callback_url, links: {} },
      'email' => { icon: 'i-woot-gmail', url: "#{google_frontend_url}/google/callback", links: { library: "#{LIBRARY}/gmail.googleapis.com" } },
      'ads' => { icon: 'i-lucide-megaphone', url: Crm::AdSpend::GoogleLogin.callback_url,
                 links: { library: "#{LIBRARY}/googleads.googleapis.com" } },
      'business' => { icon: 'i-lucide-store', url: GoogleBusiness::Login.callback_url,
                      links: { library: LIBRARY, form: 'https://support.google.com/business/contact/api_default' } }
    }
  end

  def google_login_badge(app_config)
    return { label: t('super_admin.google.missing'), tone: :warning } unless google_credentials?(app_config)

    on = google_login_enabled?(app_config)
    { label: t("super_admin.google.#{on ? 'on' : 'off'}"), tone: on ? :success : :neutral }
  end

  def google_credentials?(app_config)
    app_config.values_at('GOOGLE_OAUTH_CLIENT_ID', 'GOOGLE_OAUTH_CLIENT_SECRET').all?(&:present?)
  end

  # Same rule as the login page: on until someone turns it off.
  def google_login_enabled?(app_config)
    app_config['ENABLE_GOOGLE_OAUTH_LOGIN'].to_s != 'false'
  end

  private

  def google_frontend_url
    ENV.fetch('FRONTEND_URL', 'http://localhost:3000')
  end
end
