# Checks a provider and model chosen for an AI agent, a router or the list of the main AI:
# both are required, the account must have a key of that provider, and the model
# must not belong to another one (it would fail on every reply). A key with its
# own API address may serve any model, so there only the format is checked. An
# OpenRouter model is "maker/model" and needs the OpenRouter key turned on. "IA principal da
# conta" (AccountProvider::ACCOUNT) has no model: it only needs a main AI in the account.
#
#   Crm::Ai::ProviderChoice.new(account, 'openai', 'gpt-6-luna').errors # => { provider: :provider_without_key }
class Crm::Ai::ProviderChoice
  # settings: the ones being saved, when the main AI is in them; key: one key of the provider.
  def initialize(account, provider, model, settings: nil, key: nil)
    @account = account
    @provider = provider
    @model = model
    @settings = settings
    @key = key if key
  end

  # attribute => error code, empty when the choice can be used.
  def errors
    return { provider: account_ai_error }.compact if @provider == Crm::Ai::AccountProvider::ACCOUNT

    { provider: provider_error, model: model_error }.compact
  end

  private

  def account_ai_error
    :account_ai_missing if @account.nil? || Crm::Ai::AccountChain.new(@account, settings: @settings).main.nil?
  end

  def provider_error
    return :provider_blank if @provider.blank?
    return :provider_invalid unless Crm::Ai::AccountProvider::PROVIDERS.include?(@provider)

    :provider_without_key if key.nil?
  end

  def model_error
    return :model_blank if @model.blank?
    return :model_invalid unless Crm::Ai::AccountProvider.valid_model?(@provider, @model)

    :model_of_other_provider if key && key.api_base_url.blank? && other_provider?
  end

  def other_provider?
    owner = Crm::Ai::Pricing.provider_of(@model)
    owner.present? && owner != @provider
  end

  def key
    return @key if defined?(@key)

    @key = @account && Crm::Ai::AccountProvider.key_for(@account, @provider, @model)
  end
end
