# The account's key of one web search service (:provider is the slug, e.g. "tavily"). Administrators only.
# The key is write-only: only its last characters come back, and it is never logged.
#   PUT    /crm/ai_web_search_keys/:provider                  { crm_ai_web_search_key: { api_key, enabled, monthly_limit } }
#   DELETE /crm/ai_web_search_keys/:provider
#   POST   /crm/ai_web_search_keys/:provider/test_connection  { api_key } optional: tests a key typed and not saved yet;
#                                                             the smallest call, not recorded as usage
class Api::V1::Accounts::Crm::AiWebSearchKeysController < Api::V1::Accounts::Crm::BaseController
  include CrmAiSettingsSummary

  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents

  before_action :authorize_ai_settings
  before_action :fetch_provider

  def update
    key = web_search_key || CrmAiWebSearchKey.new(account: Current.account, provider: @provider)
    # A blank key field keeps the saved key; removing it has its own action.
    key.api_key = key_params[:api_key] if key_params[:api_key].present?
    key.enabled = ActiveModel::Type::Boolean.new.cast(key_params[:enabled]) if key_params.key?(:enabled)
    # Empty: no monthly limit.
    key.monthly_limit = key_params[:monthly_limit].presence if key_params.key?(:monthly_limit)
    key.save!
    render_summary
  end

  def destroy
    if web_search_key
      web_search_key.destroy!
      forget_choice
    end
    render_summary
  end

  def test_connection
    api_key = params[:api_key].to_s.strip.presence || web_search_key&.api_key
    error_code = api_key ? Crm::Ai::WebSearch.provider_class(@provider).new(api_key).test_connection : 'no_key'
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  private

  def authorize_ai_settings
    authorize CrmAiSetting, :update?
  end

  def fetch_provider
    @provider = params[:provider].to_s
    raise ActiveRecord::RecordNotFound unless Crm::Ai::WebSearch::PROVIDER_IDS.include?(@provider)
  end

  def web_search_key
    @web_search_key ||= CrmAiWebSearchKey.for(Current.account, @provider)
  end

  # Without the key, the service is no longer the main one or the reserve of the account.
  def forget_choice
    setting = CrmAiSetting.find_by(account_id: Current.account.id)
    return if setting.nil?

    setting.web_search_provider = nil if setting.web_search_provider == @provider
    setting.web_search_fallback_provider = nil if setting.web_search_fallback_provider == @provider
    setting.save! if setting.changed?
  end

  def key_params
    @key_params ||= params.fetch(:crm_ai_web_search_key, {}).permit(:api_key, :enabled, :monthly_limit)
  end
end
