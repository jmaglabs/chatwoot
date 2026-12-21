# The WhatsApp providers listed on Super Admin > Settings > WhatsApp. Providers with a `config_key`
# open that app config page; those with a `qr` provider (Whatsapp::Qr) open their own settings page.
module SuperAdmin::WhatsappProvidersHelper
  # App config pages that belong to this page: links to them point here instead.
  CONFIG_KEYS = %w[whatsapp_embedded waha].freeze
  # The one of them that stands for this page in the settings sidebar and overview, as "WhatsApp".
  # The others are only opened from this page, so they would show twice.
  MENU_CONFIG_KEY = 'waha'.freeze

  PROVIDERS = [
    { key: 'meta', config_key: 'whatsapp_embedded', icon: 'i-logos-meta-icon' },
    { key: 'waha', config_key: 'waha', icon: 'i-logos-whatsapp-icon' },
    { key: 'evolution_api', qr: 'evolution', icon: 'i-lucide-message-circle-more' },
    { key: 'z_api', qr: 'zapi', icon: 'i-lucide-message-circle-more' },
    { key: 'uazapi', qr: 'uazapi', icon: 'i-lucide-message-circle-more' }
  ].freeze

  def self.providers
    PROVIDERS.map do |provider|
      provider.merge(
        name: I18n.t("super_admin.whatsapp_providers.providers.#{provider[:key]}.name"),
        description: I18n.t("super_admin.whatsapp_providers.providers.#{provider[:key]}.description"),
        configured: provider[:qr] ? Whatsapp::Qr::Providers.available?(provider[:qr]) : (configured?(provider[:config_key]) if provider[:config_key])
      )
    end
  end

  def self.configured?(config_key)
    case config_key
    when 'waha' then Whatsapp::Waha::Config.available?
    when 'whatsapp_embedded' then GlobalConfig.get('WHATSAPP_APP_ID', 'WHATSAPP_APP_SECRET', 'WHATSAPP_CONFIGURATION_ID').values.all?(&:present?)
    end
  end

  # Where a provider card opens, or nil while the provider is not built.
  def whatsapp_provider_url(provider)
    return super_admin_whatsapp_qr_settings_path(provider[:qr]) if provider[:qr]

    super_admin_app_config_path(config: provider[:config_key]) if provider[:config_key]
  end

  def self.hub_config?(config_key)
    CONFIG_KEYS.include?(config_key)
  end

  def self.listed_in_menus?(config_key)
    !hub_config?(config_key) || config_key == MENU_CONFIG_KEY
  end

  # Where a settings card or link opens: this page for the configs it lists, else the config page itself.
  # SMTP has a page of its own.
  def settings_page_url(config_key)
    return super_admin_whatsapp_providers_path if SuperAdmin::WhatsappProvidersHelper.hub_config?(config_key)
    return super_admin_smtp_settings_path if config_key == 'smtp'

    super_admin_app_config_path(config: config_key)
  end

  # Settings pages for the sidebar and the overview: Official WhatsApp is left out there, because
  # Channels > WhatsApp already opens it (its page and its link stay as they were).
  def menu_settings_pages
    settings_pages.select { |feature_key, _attrs| SuperAdmin::WhatsappProvidersHelper.listed_in_menus?(feature_key) }
  end

  # [attrs, url] for each card of the settings overview.
  def settings_overview_cards
    cards = menu_settings_pages.flat_map do |feature_key, attrs|
      next whatsapp_overview_cards if feature_key == SuperAdmin::WhatsappProvidersHelper::MENU_CONFIG_KEY

      [[attrs, settings_page_url(attrs['config_key'])]]
    end
    cards.insert(1, [new_account_modules_overview_card, super_admin_new_account_modules_path])
  end

  # The settings overview shows this page as one "WhatsApp" card, where WAHA used to be, and the service window next to it.
  def whatsapp_overview_cards
    [[{ 'name' => t('super_admin.whatsapp_providers.title'), 'description' => t('super_admin.whatsapp_providers.description'),
        'icon' => 'i-logos-whatsapp-icon' }, super_admin_whatsapp_providers_path],
     [whatsapp_service_window_overview_card, super_admin_whatsapp_service_window_path]]
  end

  # The settings sidebar shows this page as "WhatsApp" in the Channels group, where WAHA used to be.
  def whatsapp_nav_item(current_config, group_key)
    { label: t('super_admin.whatsapp_providers.title'), url: super_admin_whatsapp_providers_path, group: (t(group_key) if group_key),
      icon: 'i-logos-whatsapp-icon',
      active: controller_name.in?(%w[whatsapp_providers whatsapp_qr_settings]) || SuperAdmin::WhatsappProvidersHelper.hub_config?(current_config) }
  end
end
