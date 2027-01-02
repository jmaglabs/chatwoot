# The account's keys of the AI providers, one or several of each. Administrators only. A key is
# write-only: only its last characters come back, and it is never logged. :id is the id of a key, or
# the slug of a provider (e.g. "openai") for its first key. Removing a key takes it out of the list of
# Configurações da IA (Crm::Ai::AccountChain).
#   POST   /crm/ai_provider_keys                      { crm_ai_provider_key: { provider, name, api_key, api_base_url } }  another key
#   PUT    /crm/ai_provider_keys/:id                  { crm_ai_provider_key: { name, api_key, api_base_url } }
#   DELETE /crm/ai_provider_keys/:id
#   POST   /crm/ai_provider_keys/:id/test_connection  the smallest call, not recorded as usage
class Api::V1::Accounts::Crm::AiProviderKeysController < Api::V1::Accounts::Crm::BaseController
  include CrmAiSettingsSummary

  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents

  before_action :authorize_ai_settings
  before_action :fetch_provider

  def create
    save_key(CrmAiProviderKey.new(account: Current.account, provider: @provider))
  end

  def update
    save_key(provider_key || CrmAiProviderKey.new(account: Current.account, provider: @provider))
  end

  def destroy
    provider_key&.destroy!
    render_summary
  end

  def test_connection
    error_code = Crm::Ai::AccountProvider.new(Current.account, provider: @provider, model: test_model, key: provider_key).test_connection
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  private

  def save_key(key)
    # A blank key field keeps the saved key; removing it has its own action.
    key.api_key = key_params[:api_key] if key_params[:api_key].present?
    key.api_base_url = key_params[:api_base_url] if key_params.key?(:api_base_url)
    key.name = key_params[:name] if key_params.key?(:name)
    key.save!
    render_summary
  end

  def authorize_ai_settings
    authorize CrmAiSetting, :update?
  end

  def fetch_provider
    @provider_key = CrmAiProviderKey.find_by!(account_id: Current.account.id, id: params[:id]) if params[:id].to_s.match?(/\A\d+\z/)
    @provider = @provider_key&.provider || (params[:id] || key_params[:provider]).to_s
    # OpenRouter's key is saved in Integrações > OpenRouter (ai_voice_keys).
    raise ActiveRecord::RecordNotFound unless Crm::Ai::AccountProvider::KEY_PROVIDERS.include?(@provider)
  end

  def provider_key
    @provider_key ||= CrmAiProviderKey.for(Current.account, @provider)
  end

  # Another API address may not have the provider's default model: test one that is in use.
  def test_model
    default = Crm::Ai::AccountProvider.default_model_for(@provider)
    return default if provider_key&.api_base_url.blank?

    model_in_use || default
  end

  def model_in_use
    chain = CrmAiSetting.for(Current.account).ai_chain
    item = chain.find { |choice| choice['provider'] == @provider && choice['key_id'] == provider_key.id }
    return item['model'] if item

    CrmAiAgent.where(account_id: Current.account.id, provider: @provider).where.not(model: nil).order(:id).pick(:model)
  end

  def key_params
    @key_params ||= params.require(:crm_ai_provider_key).permit(:provider, :name, :api_key, :api_base_url)
  end
end
