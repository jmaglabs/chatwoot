# The account's key of one voice service (:provider is the slug, e.g. "elevenlabs"). Administrators only.
# OpenAI is not here: its voices use the key of Provedores. The key is write-only: only its
# last characters come back, and it is never logged.
#   PUT    /crm/ai_voice_keys/:provider                  { crm_ai_voice_key: { api_key, enabled } }
#   DELETE /crm/ai_voice_keys/:provider
#   POST   /crm/ai_voice_keys/:provider/test_connection  { api_key } optional: tests a key typed and not saved yet;
#                                                        a call that costs nothing, not recorded as usage
class Api::V1::Accounts::Crm::AiVoiceKeysController < Api::V1::Accounts::Crm::BaseController
  include CrmAiSettingsSummary

  requires_account_module :ai_agents

  before_action :authorize_ai_settings
  before_action :fetch_provider

  def update
    key = voice_key || CrmAiVoiceKey.new(account: Current.account, provider: @provider)
    # A blank key field keeps the saved key; removing it has its own action.
    key.api_key = key_params[:api_key] if key_params[:api_key].present?
    key.enabled = ActiveModel::Type::Boolean.new.cast(key_params[:enabled]) if key_params.key?(:enabled)
    key.save!
    render_summary
  end

  # The agents that chose this service answer in text until there is a key again.
  def destroy
    voice_key&.destroy!
    render_summary
  end

  def test_connection
    api_key = params[:api_key].to_s.strip.presence || voice_key&.api_key
    error_code = api_key ? Crm::Ai::Voice.provider_class(@provider).new(api_key).test_connection : 'no_key'
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  private

  def authorize_ai_settings
    authorize CrmAiSetting, :update?
  end

  def fetch_provider
    @provider = params[:provider].to_s
    raise ActiveRecord::RecordNotFound unless Crm::Ai::Voice::KEY_PROVIDERS.include?(@provider)
  end

  def voice_key
    @voice_key ||= CrmAiVoiceKey.for(Current.account, @provider)
  end

  def key_params
    @key_params ||= params.fetch(:crm_ai_voice_key, {}).permit(:api_key, :enabled)
  end
end
