# Fork modules a super admin turns on or off per client account.
# The list lives in config/features.yml (entries with `module: true`); each
# module is a normal account feature flag, so Featurable stores it and the
# account payload (`features`) carries it to the dashboard. Turning a module
# off only hides and refuses it: no data is deleted.
module AccountModules
  NAMES = Featurable::FEATURE_LIST.select { |feature| feature['module'] }.pluck('name').freeze
  # Modules a new account starts with (`enabled: true`); meta_capi starts off.
  DEFAULT_ON = Featurable::FEATURE_LIST.select { |feature| feature['module'] && feature['enabled'] }.pluck('name').freeze

  # error_code of Crm::Outbound messages skipped because their module is off.
  DISABLED_CODE = 'module_disabled'.freeze

  # Which module sends each CrmOutboundMessage source_type (campaign and test have none).
  OUTBOUND_SOURCES = {
    'followup' => 'crm_followups',
    'ai_agent' => 'ai_agents',
    'ai_handoff' => 'ai_agents',
    'lead_source' => 'crm_leads'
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

  def outbound_module(source_type)
    OUTBOUND_SOURCES[source_type.to_s]
  end

  def label(name, locale: I18n.locale)
    I18n.t("account_modules.#{name}.name", locale: locale, default: name.to_s.humanize)
  end
end
