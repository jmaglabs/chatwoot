# Captain tasks with the account's own AI settings (Configurações > Inteligência
# artificial) or, for features that allow it, the account's OpenAI integration.
# There is no instance-wide key. The account key never leaves
# Crm::Ai::AccountProvider: only the source (:account or :hook) is kept here.
module Captain::AccountLlmCredential
  # The account's OpenAI integration key always talks to api.openai.com.
  HOOK_API_BASE = "#{LlmConstants::OPENAI_API_ENDPOINT}/v1".freeze

  private

  def account_llm_credential
    { source: :account } if account_provider.configured?
  end

  def account_provider
    @account_provider ||= Crm::Ai::AccountProvider.new(CrmAiSetting.for(account))
  end

  def with_llm_context(credential, &)
    return Llm::Config.with_api_key(credential[:api_key], api_base: HOOK_API_BASE, &) if credential[:source] == :hook

    account_provider.with_context(&)
  end

  # With the account key, the model set for the account's own API address (or any
  # non-OpenAI provider's model) replaces the feature default.
  def account_model(model)
    return model if llm_credential[:source] == :hook
    return model if account_provider.provider == 'openai' && account_provider.address_model.nil?

    account_provider.model
  end

  # OpenAI's own address with a model the app knows: the Responses API and
  # reasoning settings apply. Otherwise the provider is named and the model is
  # sent as is.
  def chat_options(model, feature)
    return Captain::ResponsesConfig.options(model: model, temperature: nil, feature: feature) if standard_openai_request?(model)

    provider = llm_credential[:source] == :hook ? 'openai' : account_provider.provider
    { provider: provider.to_sym, assume_model_exists: true }
  end

  def request_metadata(model, feature)
    return {} unless standard_openai_request?(model)

    Captain::ResponsesConfig.request_metadata(model: model, feature: feature)
  end

  def standard_openai_request?(model)
    return false unless Llm::Models.provider_for(model) == 'openai'

    llm_credential[:source] == :hook || account_provider.standard_openai?
  end
end
