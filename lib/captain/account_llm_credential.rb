# Captain tasks with the account's own AI settings (Configurações > Inteligência
# artificial). The provider and model are the ones of the AI agent of the conversation or, without
# one, the choice in "Funções sem agente"; when it fails, the reserves of the account answer
# (Crm::Ai::AccountChain). There is no instance-wide key. The account key never leaves
# Crm::Ai::AccountProvider: only the source (:account) is kept here.
module Captain::AccountLlmCredential
  private

  def account_llm_credential
    { source: :account } if account_provider.configured?
  end

  def account_provider
    @account_provider ||= Crm::Ai::AccountProvider.resolve(account, conversation: conversation)
  end

  # Runs the request with the AI chosen and, while the provider fails, with each reserve. Not with
  # tools, which may have run before the failure.
  def with_account_reserves(tools)
    chosen = account_provider
    candidates = (Crm::Ai::AccountChain.new(account).candidates(chosen) if tools.none?).presence || [chosen]
    response = nil
    candidates.each do |candidate|
      @account_provider = candidate
      @provider_error = nil
      response = yield
      break unless reserve_may_answer?(candidate)
    end
    response
  ensure
    @account_provider = chosen
  end

  # What the call said about the key is kept, as in Crm::Ai::Client.
  def reserve_may_answer?(candidate)
    if @provider_error.nil?
      candidate.key&.works!
      return false
    end
    return false if Crm::Ai::Errors::PROVIDER.none? { |klass| @provider_error.is_a?(klass) }

    code = Crm::Ai::Errors.code_for(@provider_error)
    candidate.key&.refused!(code) if Crm::Ai::Errors.refused?(@provider_error)
    Crm::Ai::Errors::NO_RESERVE.exclude?(code)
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
