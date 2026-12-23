# The account's key of one AI provider (:provider is the slug, e.g. "openai"). Administrators only.
# The key is write-only: only its last characters come back, and it is never logged. Removing a key
# stops the agents that use that provider; nothing moves to another one.
#   PUT    /crm/ai_provider_keys/:provider                  { crm_ai_provider_key: { api_key, api_base_url } }
#   DELETE /crm/ai_provider_keys/:provider
#   POST   /crm/ai_provider_keys/:provider/test_connection  the smallest call, not recorded as usage
class Api::V1::Accounts::Crm::AiProviderKeysController < Api::V1::Accounts::Crm::BaseController
  include CrmAiSettingsSummary

  requires_account_module :ai_agents

  before_action :authorize_ai_settings
  before_action :fetch_provider

  def update
    key = provider_key || CrmAiProviderKey.new(account: Current.account, provider: @provider)
    # A blank key field keeps the saved key; removing it has its own action.
    key.api_key = key_params[:api_key] if key_params[:api_key].present?
    key.api_base_url = key_params[:api_base_url] if key_params.key?(:api_base_url)
    key.save!
    render_summary
  end

  def destroy
    provider_key&.destroy!
    render_summary
  end

  def test_connection
    error_code = Crm::Ai::AccountProvider.new(Current.account, provider: @provider, model: test_model).test_connection
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  private

  def authorize_ai_settings
    authorize CrmAiSetting, :update?
  end

  def fetch_provider
    @provider = params[:provider].to_s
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

    setting = CrmAiSetting.for(Current.account)
    return setting.agentless_model if setting.agentless_provider == @provider

    CrmAiAgent.where(account_id: Current.account.id, provider: @provider).where.not(model: nil).order(:id).pick(:model) || default
  end

  def key_params
    @key_params ||= params.require(:crm_ai_provider_key).permit(:api_key, :api_base_url)
  end
end
