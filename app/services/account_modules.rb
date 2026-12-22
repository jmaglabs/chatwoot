# Fork modules a super admin turns on or off per client account.
# The list lives in config/features.yml (entries with `module: true`); each
# module is a normal account feature flag, so Featurable stores it and the
# account payload (`features`) carries it to the dashboard. Turning a module
# off only hides and refuses it: no data is deleted.
module AccountModules
  NAMES = Featurable::FEATURE_LIST.select { |feature| feature['module'] }.pluck('name').freeze
  # Modules a new account starts with (`enabled: true`); meta_capi starts off.
  DEFAULT_ON = Featurable::FEATURE_LIST.select { |feature| feature['module'] && feature['enabled'] }.pluck('name').freeze

  # InstallationConfig with the super admin's choice for new accounts.
  NEW_ACCOUNT_CONFIG = 'ACCOUNT_MODULE_DEFAULTS'.freeze

  # error_code of Crm::Outbound messages skipped because their module is off.
  DISABLED_CODE = 'module_disabled'.freeze

  # Groups of the Super Admin "Recursos" tab, in display order. Every module is
  # in exactly one group (spec/services/account_modules_spec.rb).
  GROUPS = {
    'channels' => %w[
      channel_whatsapp_cloud channel_whatsapp_embedded channel_whatsapp_waha channel_twilio
      channel_email webmail channel_instagram channel_facebook channel_tiktok channel_telegram
      channel_line channel_sms channel_website channel_api
    ],
    'calls' => %w[whatsapp_calls whatsapp_outbound_calls],
    'crm' => %w[inbox_hub crm_funnels crm_leads crm_ads crm_followups crm_campaigns campaigns support_cases],
    'ai' => %w[ai_agents chatbots agent_bots],
    'integrations' => %w[external_contact_lookup whatsapp_flows meta_capi api_and_webhooks integrations],
    'reports' => %w[reports new_reports conversation_pdf_export help_center automations macros data_import companies]
  }.freeze

  # Module that a new inbox of each InboxesController channel type needs; WhatsApp
  # depends on the provider (WHATSAPP_PROVIDERS).
  CHANNEL_TYPES = {
    'web_widget' => 'channel_website',
    'api' => 'channel_api',
    'email' => 'channel_email',
    'line' => 'channel_line',
    'telegram' => 'channel_telegram',
    'sms' => 'channel_sms',
    'twilio_voice' => 'channel_twilio'
  }.freeze

  # Channel::Whatsapp provider => module. 'default' is the legacy 360dialog official API.
  WHATSAPP_PROVIDERS = {
    'whatsapp_cloud' => 'channel_whatsapp_cloud',
    'default' => 'channel_whatsapp_cloud',
    'waha' => 'channel_whatsapp_waha',
    # WhatsApp Web through Evolution API, Uazapi and Z-API: the same module as WAHA.
    'evolution' => 'channel_whatsapp_waha',
    'uazapi' => 'channel_whatsapp_waha',
    'zapi' => 'channel_whatsapp_waha'
  }.freeze

  # Which module sends each CrmOutboundMessage source_type (campaign and test have none).
  OUTBOUND_SOURCES = {
    'followup' => 'crm_followups',
    'ai_agent' => 'ai_agents',
    'ai_handoff' => 'ai_agents',
    'ai_router' => 'ai_agents',
    'ai_closed' => 'ai_agents',
    'ai_case' => 'ai_agents',
    'lead_source' => 'crm_leads',
    'chatbot' => 'chatbots',
    'ai_team' => 'ai_agents'
  }.freeze

  module_function

  def enabled?(account, name)
    raise ArgumentError, "Unknown account module: #{name}" unless NAMES.include?(name.to_s)
    return false if account.nil?

    account.feature_enabled?(name.to_s)
  end

  def enabled_for?(account_id, name)
    enabled?(Account.find_by(id: account_id), name)
  end

  # Names of the modules that are on, in the features.yml order.
  def enabled_names(account)
    NAMES.select { |name| account.feature_enabled?(name) }
  end

  # Modules a new account starts with: the choice saved in Super Admin > Settings >
  # New account resources, else the account feature defaults (as before the page).
  def new_account_names
    choices = new_account_choices
    defaults = InstallationConfig.find_by(name: 'ACCOUNT_LEVEL_FEATURE_DEFAULTS')&.value
    default_names = defaults.blank? ? DEFAULT_ON : defaults.select { |feature| feature['enabled'] }.pluck('name')
    NAMES.select { |name| choices.fetch(name) { default_names.include?(name) } }
  end

  # { name => true/false } saved by the page; empty until the first save. A module
  # created after the last save is not in it and follows the feature defaults.
  def new_account_choices
    value = InstallationConfig.find_by(name: NEW_ACCOUNT_CONFIG)&.value
    value.is_a?(Hash) ? value.to_h.slice(*NAMES) : {}
  end

  # Locked: the generic installation config form would save the hash as plain text. Returns the config.
  def save_new_account_names!(names)
    config = InstallationConfig.find_or_initialize_by(name: NEW_ACCOUNT_CONFIG)
    config.update!(value: NAMES.index_with { |name| names.include?(name) }, locked: true)
    config
  end

  # Audit of the last save: who, when and which modules were switched; nil when there is none.
  def last_new_account_change
    Audited::Audit.joins('INNER JOIN installation_configs ON installation_configs.id = audits.auditable_id')
                  .where(auditable_type: 'InstallationConfig', installation_configs: { name: NEW_ACCOUNT_CONFIG })
                  .order(id: :desc).first
  end

  # Module needed to create an inbox of this type (and WhatsApp provider), or nil.
  def channel_module(channel_type, provider = nil)
    return WHATSAPP_PROVIDERS.fetch(provider.presence || 'default', 'channel_whatsapp_cloud') if channel_type.to_s == 'whatsapp'

    CHANNEL_TYPES[channel_type.to_s]
  end

  def outbound_module(source_type)
    OUTBOUND_SOURCES[source_type.to_s]
  end

  def label(name, locale: I18n.locale)
    I18n.t("account_modules.#{name}.name", locale: locale, default: name.to_s.humanize)
  end
end
