# Captain tasks with the account's own AI settings (Configurações > Inteligência
# artificial). The provider and model are the ones of the AI agent of the conversation or, without
# one, the choice in "Funções sem agente". There is no instance-wide key. The account key never leaves
# Crm::Ai::AccountProvider: only the source (:account) is kept here.
module Captain::AccountLlmCredential
  private

  def account_llm_credential
    { source: :account } if account_provider.configured?
  end

  def account_provider
    @account_provider ||= Crm::Ai::AccountProvider.resolve(account, conversation: conversation)
  end

  # OpenAI's own address with a model the app knows: the Responses API and
  # reasoning settings apply. Otherwise the provider is named and the model is
  # sent as is.
  def chat_options(model, feature)
    return Captain::ResponsesConfig.options(model: model, temperature: nil, feature: feature) if standard_openai_request?(model)

    { provider: account_provider.provider.to_sym, assume_model_exists: true }
  end

  def request_metadata(model, feature)
    return {} unless standard_openai_request?(model)

    Captain::ResponsesConfig.request_metadata(model: model, feature: feature)
  end

  def standard_openai_request?(model)
    Llm::Models.provider_for(model) == 'openai' && account_provider.standard_openai?
  end
end
