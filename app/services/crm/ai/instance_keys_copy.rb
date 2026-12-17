# Copies the AI keys the Super Admin used to keep (installation settings) to
# account 1, the account created with the installation, encrypted, so its AI
# keeps working after the Super Admin page was removed. Used once, by a data
# migration. Other accounts get nothing: each one sets its own key.
#
# - Runs only when account 1 exists.
# - Never overwrites a key the account already saved.
# - Never returns, logs or prints a key: only a short status.
class Crm::Ai::InstanceKeysCopy
  PROVIDER_CONFIGS = {
    'openai' => { key: 'CAPTAIN_OPEN_AI_API_KEY', model: 'CAPTAIN_OPEN_AI_MODEL' },
    'anthropic' => { key: 'CRM_TRIAGE_ANTHROPIC_API_KEY', model: 'CRM_TRIAGE_ANTHROPIC_MODEL' },
    'gemini' => { key: 'CRM_TRIAGE_GEMINI_API_KEY', model: 'CRM_TRIAGE_GEMINI_MODEL' }
  }.freeze
  PROVIDER_CONFIG = 'CRM_TRIAGE_PROVIDER'.freeze
  TARGET_ACCOUNT_ID = 1
  OPENAI_ENDPOINT_CONFIG = 'CAPTAIN_OPEN_AI_ENDPOINT'.freeze
  OPENROUTER_KEY_CONFIG = 'CAPTAIN_OPENROUTER_API_KEY'.freeze

  # Returns a short status, e.g. "copied: provider key, OpenRouter key".
  def perform
    account = Account.find_by(id: TARGET_ACCOUNT_ID)
    return "skipped: account #{TARGET_ACCOUNT_ID} does not exist" if account.nil?
    return 'skipped: encryption is not configured' unless CrmAiSetting.encryption_available?

    setting = CrmAiSetting.for(account)
    copied = [copy_provider(setting), copy_openrouter_key(setting)].compact
    return 'nothing to copy' if copied.empty?

    setting.save!
    "copied to account #{setting.account_id}: #{copied.join(', ')}"
  end

  private

  def copy_provider(setting)
    return if setting.api_key_present?

    provider = source_provider
    return if provider.nil?

    setting.provider = provider
    setting.api_key = value_of(PROVIDER_CONFIGS[provider][:key])
    model = value_of(PROVIDER_CONFIGS[provider][:model])
    setting.model = model if model&.match?(Crm::Ai::AccountProvider::MODEL_FORMAT)
    setting.api_base_url = openai_api_base if provider == 'openai'
    'provider key'
  end

  # The provider the instance used for triage when it has a key; otherwise the
  # first provider with a key (OpenAI first, as Captain used it).
  def source_provider
    chosen = value_of(PROVIDER_CONFIG)&.downcase
    return chosen if PROVIDER_CONFIGS.key?(chosen) && value_of(PROVIDER_CONFIGS[chosen][:key]).present?

    PROVIDER_CONFIGS.keys.find { |provider| value_of(PROVIDER_CONFIGS[provider][:key]).present? }
  end

  # A custom OpenAI address, only when it passes the same checks as the screen.
  def openai_api_base
    endpoint = value_of(OPENAI_ENDPOINT_CONFIG)&.chomp('/')
    return if endpoint.blank? || endpoint == LlmConstants::OPENAI_API_ENDPOINT

    url = "#{endpoint}/v1"
    url if Integrations::ExternalContactLookup::EndpointPolicy.violation(url).nil?
  end

  def copy_openrouter_key(setting)
    return if setting.openrouter_api_key_present?

    key = value_of(OPENROUTER_KEY_CONFIG)
    return if key.blank?

    setting.openrouter_api_key = key
    'OpenRouter key'
  end

  def value_of(name)
    InstallationConfig.find_by(name: name)&.value.presence&.to_s&.strip
  end
end
