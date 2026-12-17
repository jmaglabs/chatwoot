# CRM AI settings of the account plus this month's usage summary. Administrators only.
# Key data never leaves Super Admin: only whether a provider is configured. The
# monthly budget and the alert are set in Super Admin: shown here, never changed.
class Api::V1::Accounts::Crm::AiSettingsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  before_action :authorize_ai_settings
  before_action :fetch_setting

  def show
    load_summary
  end

  def update
    return render_budget_locked if budget_change_requested?

    @setting.update!(setting_params)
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

  def load_summary
    @budget = Crm::Ai::Budget.new(Current.account, settings: @setting)
    @provider = SupportTriage::Provider.new(Current.account, provider: @setting.provider, model: @setting.model)
    month_usages = CrmAiUsage.where(account_id: Current.account.id).created_between(@budget.month_range)
    @calls_by_feature = month_usages.group(:feature, :status).count
    @cost_by_feature = month_usages.group(:feature).sum(:cost_cents)
    @blocked_reason = Crm::Ai::Client.new(account: Current.account, feature: 'agent').blocked_reason
  end

  def setting_params
    params.require(:crm_ai_setting).permit(:enabled, :provider, :model, :self_learning_enabled)
  end

  # Sending the saved values back is fine; only a different value is refused.
  def budget_change_requested?
    requested = params.require(:crm_ai_setting)
    CrmAiSetting::BUDGET_ATTRIBUTES.any? do |name|
      requested.key?(name) && CrmAiSetting.type_for_attribute(name).cast(requested[name]) != @setting.public_send(name)
    end
  end

  def render_budget_locked
    render json: { message: I18n.t('crm_ai_settings.errors.budget_locked'), attributes: CrmAiSetting::BUDGET_ATTRIBUTES },
           status: :unprocessable_content
  end
end
