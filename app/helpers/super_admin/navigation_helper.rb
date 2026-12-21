module SuperAdmin::NavigationHelper
  include SuperAdmin::WhatsappProvidersHelper

  NAV_ICONS = {
    'accounts' => 'i-lucide-building-2',
    'users' => 'i-lucide-users',
    'platform_apps' => 'i-lucide-blocks',
    'platform_banners' => 'i-lucide-megaphone'
  }.freeze

  # Routed resources that are reached from other pages instead of the navigation.
  HIDDEN_RESOURCES = %w[dashboard access_tokens installation_configs webhook_audits email_audits].freeze

  # Always in the tab bar on small screens; on phones the others sit behind "More".
  PINNED_RESOURCES = %w[accounts users].freeze

  # Names short enough to sit under an icon in that tab bar.
  TAB_LABELS = {
    'platform_apps' => 'super_admin.navigation.tabs.platform_apps',
    'platform_banners' => 'super_admin.navigation.tabs.platform_banners'
  }.freeze

  # Heading each feature's page sits under in the settings list. Pages not listed stay at the top.
  SETTINGS_GROUPS = {
    'super_admin.navigation.settings_groups.product' => %w[branding smtp],
    'super_admin.navigation.settings_groups.channels' => %w[email messenger instagram tiktok waha],
    'super_admin.navigation.settings_groups.authentication' => %w[google microsoft],
    'super_admin.navigation.settings_groups.integrations' => %w[stripe linear notion slack shopify]
  }.freeze

  def settings_open?
    controller_name.in? %w[settings app_configs whatsapp_providers whatsapp_qr_settings new_account_modules smtp_settings whatsapp_service_windows]
  end

  def monitor_open?
    controller_name.in? %w[instance_statuses user_diagnostics webhook_audits email_audits]
  end

  def settings_pages
    @settings_pages ||= begin
      features = SuperAdmin::FeaturesHelper.available_features.select do |_feature, attrs|
        attrs['config_key'].present? && attrs['enabled']
      end

      pages = [['general', { 'config_key' => 'general', 'name' => t('super_admin.settings.pages.general'), 'icon' => 'i-lucide-sliders-horizontal' }]]
      if ChatwootApp.chatwoot_cloud?
        pages << ['internal', { 'config_key' => 'internal', 'name' => t('super_admin.settings.pages.internal'),
                                'description' => t('super_admin.settings.pages.internal_description'), 'icon' => 'i-lucide-lock-keyhole' }]
      end

      pages + features.to_a
    end
  end

  def primary_nav_items
    instance = t('super_admin.navigation.groups.instance')
    [
      { label: t('super_admin.navigation.dashboard'), url: super_admin_root_path, icon: 'i-lucide-layout-dashboard',
        active: current_page?(super_admin_root_path), pinned: true },
      *resource_nav_items,
      { label: t('super_admin.navigation.settings'), url: super_admin_settings_path, icon: 'i-lucide-settings', active: settings_open?,
        pinned: true, group: instance },
      { label: t('super_admin.navigation.monitor'), url: super_admin_instance_status_path, icon: 'i-lucide-activity', active: monitor_open?,
        group: instance }
    ]
  end

  def settings_nav_items(current_config = nil)
    overview = { label: t('super_admin.navigation.overview'), url: super_admin_settings_path, icon: 'i-lucide-layout-grid',
                 active: controller_name == 'settings' }

    menu_settings_pages.flat_map do |feature_key, attrs|
      group_key = SETTINGS_GROUPS.keys.find { |key| SETTINGS_GROUPS[key].include?(feature_key) }
      next [whatsapp_nav_item(current_config, group_key), whatsapp_service_window_nav_item(group_key)] if feature_key == 'waha'

      { label: attrs['name'], url: settings_page_url(attrs['config_key']), group: (t(group_key) if group_key),
        icon: attrs['icon'], active: attrs['config_key'] == current_config && !SuperAdmin::WhatsappProvidersHelper.hub_config?(current_config) }
    end.insert(1, new_account_modules_nav_item).unshift(overview)
  end

  # Settings and Monitor swap the sidebar for their own links; nil on every other page.
  def section_nav
    if settings_open?
      current_config = { 'app_configs' => params[:config] || 'general', 'smtp_settings' => 'smtp' }[controller_name]
      { label: t('super_admin.navigation.settings'), items: settings_nav_items(current_config) }
    elsif monitor_open?
      { label: t('super_admin.navigation.monitor'), items: monitor_nav_items }
    end
  end

  def monitor_nav_items
    [
      { label: t('super_admin.navigation.instance_health'), url: super_admin_instance_status_path, icon: 'i-lucide-heart-pulse',
        active: controller_name == 'instance_statuses' },
      { label: t('super_admin.navigation.user_diagnostics'), url: super_admin_user_diagnostics_path, icon: 'i-lucide-stethoscope',
        active: controller_name == 'user_diagnostics' },
      { label: t('super_admin.webhook_audits.title'), url: super_admin_webhook_audits_path, icon: 'i-lucide-activity',
        active: controller_name == 'webhook_audits' },
      { label: t('super_admin.email_audits.title'), url: super_admin_email_audits_path, icon: 'i-lucide-mail-check',
        active: controller_name == 'email_audits' },
      { label: t('super_admin.navigation.sidekiq_dashboard'), url: sidekiq_web_path, icon: 'i-lucide-layers', external: true }
    ]
  end

  def nav_resources
    Administrate::Namespace.new(namespace).resources_with_index_route.reject do |resource|
      HIDDEN_RESOURCES.include?(resource) || (resource == 'platform_banners' && !ChatwootApp.chatwoot_cloud?)
    end
  end

  # superadmin.js keeps the tab last opened on a page in this cookie, so the page renders with that tab open.
  def active_tab(tabs)
    path, key = cookies[:super_admin_tab].to_s.split('#', 2)
    path == request.path && tabs.any? { |tab| tab[:key] == key } ? key : tabs.first[:key]
  end

  private

  def resource_nav_items
    nav_resources.map do |resource|
      tab_label_key = TAB_LABELS[resource]
      label = t("super_admin.navigation.resources.#{resource}", default: display_resource_name(resource))
      { label: label, tab_label: (t(tab_label_key) if tab_label_key), url: resource_index_route(resource),
        icon: NAV_ICONS[resource], active: nav_link_state(resource) == :active,
        pinned: PINNED_RESOURCES.include?(resource), group: t('super_admin.navigation.groups.manage') }
    end
  end
end
