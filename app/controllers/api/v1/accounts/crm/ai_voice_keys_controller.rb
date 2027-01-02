# The account's keys of the voice services: one of each, and one or several of OpenRouter, which is
# an AI provider too. :id is the id of a key or the slug (elevenlabs, inworld, deepgram or openrouter) for the first one.
# Administrators only. The key is write-only: only its last characters come back, and it is
# never logged.
#   POST   /crm/ai_voice_keys                      { crm_ai_voice_key: { provider, name, api_key } }  another key
#   PUT    /crm/ai_voice_keys/:id                  { crm_ai_voice_key: { name, api_key, enabled } }
#   DELETE /crm/ai_voice_keys/:id
#   POST   /crm/ai_voice_keys/:id/test_connection  { api_key } optional: tests a key typed and not saved yet;
#                                                  a call that costs nothing, not recorded as usage
class Api::V1::Accounts::Crm::AiVoiceKeysController < Api::V1::Accounts::Crm::BaseController
  include CrmAiSettingsSummary

  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents

  before_action :authorize_ai_settings
  before_action :fetch_provider

  def create
    save_key(CrmAiVoiceKey.new(account: Current.account, provider: @provider))
  end

  def update
    save_key(voice_key || CrmAiVoiceKey.new(account: Current.account, provider: @provider))
  end

  # The agents that chose this service answer in text until there is a key again.
  def destroy
    voice_key&.destroy!
    render_summary
  end

  def test_connection
    typed = params[:api_key].to_s.strip.presence
    api_key = typed || voice_key&.api_key
    error_code = api_key ? Crm::Ai::Voice.provider_class(@provider).new(api_key).test_connection : 'no_key'
    remember(error_code) if typed.nil? && voice_key
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  private

  def save_key(key)
    # A blank key field keeps the saved key; removing it has its own action.
    key.api_key = key_params[:api_key] if key_params[:api_key].present?
    key.enabled = ActiveModel::Type::Boolean.new.cast(key_params[:enabled]) if key_params.key?(:enabled)
    key.name = key_params[:name] if key_params.key?(:name)
    key.save!
    render_summary
  end

  # A key that works again is no longer skipped by the calls that have a reserve.
  def remember(error_code)
    code = Crm::Ai::AccountProvider::OPENROUTER_TEST_CODES[error_code]
    return voice_key.works! if error_code.nil?

    voice_key.refused!(code) if Crm::Ai::Errors::REFUSED.include?(code)
  end

  def authorize_ai_settings
    authorize CrmAiSetting, :update?
  end

  def fetch_provider
    @voice_key = CrmAiVoiceKey.find_by!(account_id: Current.account.id, id: params[:id]) if params[:id].to_s.match?(/\A\d+\z/)
    @provider = @voice_key&.provider || (params[:id] || key_params[:provider]).to_s
    raise ActiveRecord::RecordNotFound unless Crm::Ai::Voice::KEY_PROVIDERS.include?(@provider)
  end

  def voice_key
    @voice_key ||= CrmAiVoiceKey.for(Current.account, @provider)
  end

  def key_params
    @key_params ||= params.fetch(:crm_ai_voice_key, {}).permit(:provider, :name, :api_key, :enabled)
  end
end
