# AI settings of the account (Configurações > Inteligência artificial) plus this
# month's usage summary. Administrators only. The account brings its own
# provider key and, optionally, an OpenRouter key: they are write-only here
# (only the last characters come back) and are never logged. The monthly
# budget is optional.
class Api::V1::Accounts::Crm::AiSettingsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  KEY_PARAMS = %i[api_key openrouter_api_key].freeze

  before_action :authorize_ai_settings
  before_action :fetch_setting

  def show
    load_summary
  end

  def update
    assign_budget
    @setting.assign_attributes(setting_params.except(*KEY_PARAMS, :monthly_budget_cents, :alert_threshold_percent))
    # A blank key field keeps the saved key; removing it has its own action.
    KEY_PARAMS.each { |name| @setting.public_send("#{name}=", setting_params[name]) if setting_params[name].present? }
    @setting.save!
    load_summary
    render :show
  end

  # "Testar conexão": the smallest call with the saved key. Not recorded as usage.
  def test_connection
    error_code = Crm::Ai::AccountProvider.new(@setting).test_connection
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  def remove_api_key
    @setting.remove_api_key.save! if @setting.persisted?
    load_summary
    render :show
  end

  # "Testar" for the OpenRouter key: a free call that only checks the key.
  def test_openrouter
    error_code = Captain::JevClient.test_key(@setting.openrouter_api_key)
    render json: { ok: error_code.nil?, error_code: error_code }
  end

  def remove_openrouter_api_key
    @setting.remove_openrouter_api_key.save! if @setting.persisted?
    load_summary
    render :show
  end

  private

  def authorize_ai_settings
    authorize CrmAiSetting, "#{action_name}?"
  end

  def fetch_setting
    @setting = CrmAiSetting.for(Current.account)
  end

  def assign_budget
    return unless CrmAiSetting::BUDGET_ATTRIBUTES.any? { |name| setting_params.key?(name) }

    budget = setting_params.key?(:monthly_budget_cents) ? setting_params[:monthly_budget_cents].presence : @setting.monthly_budget_cents
    threshold = setting_params.fetch(:alert_threshold_percent, @setting.alert_threshold_percent)
    @setting.assign_budget(budget, threshold)
  end

  def load_summary
    @budget = Crm::Ai::Budget.new(Current.account, settings: @setting)
    @provider = Crm::Ai::AccountProvider.new(@setting)
    month_usages = CrmAiUsage.where(account_id: Current.account.id).created_between(@budget.month_range)
    @calls_by_feature = month_usages.group(:feature, :status).count
    @cost_by_feature = month_usages.group(:feature).sum(:cost_cents)
    @blocked_reason = Crm::Ai::Client.new(account: Current.account, feature: 'agent').blocked_reason
  end

  def setting_params
    @setting_params ||= params.require(:crm_ai_setting).permit(:enabled, :provider, :model, :self_learning_enabled, :api_key,
                                                               :openrouter_api_key, :api_base_url, :monthly_budget_cents,
                                                               :alert_threshold_percent)
  end
end
