# The WhatsApp providers listed on Super Admin > Settings > WhatsApp. Providers with a `config_key`
# open that app config page; the others are not built yet and show as "coming soon".
module SuperAdmin::WhatsappProvidersHelper
  # App config pages that belong to this page: links to them point here instead.
  CONFIG_KEYS = %w[whatsapp_embedded waha].freeze

  PROVIDERS = [
    { key: 'meta', config_key: 'whatsapp_embedded', icon: 'i-logos-meta-icon' },
    { key: 'waha', config_key: 'waha', icon: 'i-logos-whatsapp-icon' },
    { key: 'evolution_api', icon: 'i-lucide-message-circle-more' },
    { key: 'z_api', icon: 'i-lucide-message-circle-more' },
    { key: 'uazapi', icon: 'i-lucide-message-circle-more' }
  ].freeze

  def self.providers
    PROVIDERS.map do |provider|
      provider.merge(
        name: I18n.t("super_admin.whatsapp_providers.providers.#{provider[:key]}.name"),
        description: I18n.t("super_admin.whatsapp_providers.providers.#{provider[:key]}.description"),
        configured: (configured?(provider[:config_key]) if provider[:config_key])
      )
    end
  end

  def self.configured?(config_key)
    case config_key
    when 'waha' then Whatsapp::Waha::Config.available?
    when 'whatsapp_embedded' then GlobalConfig.get('WHATSAPP_APP_ID', 'WHATSAPP_APP_SECRET', 'WHATSAPP_CONFIGURATION_ID').values.all?(&:present?)
    end
  end

  def self.hub_config?(config_key)
    CONFIG_KEYS.include?(config_key)
  end

  # Where a settings card or link opens: this page for the configs it lists, else the config page itself.
  def settings_page_url(config_key)
    return super_admin_whatsapp_providers_path if SuperAdmin::WhatsappProvidersHelper.hub_config?(config_key)

    super_admin_app_config_path(config: config_key)
  end

  # The settings sidebar shows this page as "WhatsApp" in the Channels group, where WAHA used to be.
  def whatsapp_nav_item(current_config, group_key)
    { label: t('super_admin.whatsapp_providers.title'), url: super_admin_whatsapp_providers_path, group: (t(group_key) if group_key),
      icon: 'i-logos-whatsapp-icon',
      active: controller_name == 'whatsapp_providers' || SuperAdmin::WhatsappProvidersHelper.hub_config?(current_config) }
  end
end
