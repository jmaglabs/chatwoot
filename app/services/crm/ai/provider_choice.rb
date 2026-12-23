# Checks a provider and model chosen for an AI agent or for AI without an agent:
# both are required, the account must have a key of that provider, and the model
# must not belong to another one (it would fail on every reply). A key with its
# own API address may serve any model, so there only the format is checked. An
# OpenRouter model is "maker/model" and needs the OpenRouter key turned on.
#
#   Crm::Ai::ProviderChoice.new(account, 'openai', 'gpt-6-luna').errors # => { provider: :provider_without_key }
class Crm::Ai::ProviderChoice
  def initialize(account, provider, model)
    @account = account
    @provider = provider
    @model = model
  end

  # attribute => error code, empty when the choice can be used.
  def errors
    { provider: provider_error, model: model_error }.compact
  end

  private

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

    @key = @account && Crm::Ai::AccountProvider.key_for(@account, @provider)
  end
end
