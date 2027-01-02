# AI settings of the account (Configurações > Inteligência artificial) plus this
# month's usage summary: the optional monthly budget, self-learning and the
# main AI and its reserves (ai_chain, also what the Equipe de IA and AI without an agent use), what new agents
# start with and the web search of the agents. The keys have their own endpoints
# (AiProviderKeysController, AiWebSearchKeysController). Administrators change them;
# the roles with ai_agent_manage read the summary for the AI agent form.
class Api::V1::Accounts::Crm::AiSettingsController < Api::V1::Accounts::Crm::BaseController
  include CrmAiSettingsSummary

  # The AI of the account (keys, main AI, budget and usage) serves every system.
  account_system :any
  requires_account_module :ai_agents

  before_action :authorize_ai_settings

  def show
    render_summary
  end

  def update
    @setting = CrmAiSetting.for(Current.account)
    assign_budget
    @setting.assign_attributes(setting_params.except(:monthly_budget_cents, :alert_threshold_percent))
    @setting.save!
    render_summary
  end

  # Every agent and router on the main AI of the account.
  def use_account_ai
    return render_could_not_create_error(CrmAiSetting.error_text(:account_ai_missing)) unless Crm::Ai::Readiness.new(Current.account).main?

    Crm::Ai::UseAccountAi.new(Current.account, user: Current.user).perform
    render_summary
  end

  private

  def authorize_ai_settings
    authorize CrmAiSetting, action_name == 'show' ? :summary? : :update?
  end

  def assign_budget
    return unless CrmAiSetting::BUDGET_ATTRIBUTES.any? { |name| setting_params.key?(name) }

    budget = setting_params.key?(:monthly_budget_cents) ? setting_params[:monthly_budget_cents].presence : @setting.monthly_budget_cents
    threshold = setting_params.fetch(:alert_threshold_percent, @setting.alert_threshold_percent)
    @setting.assign_budget(budget, threshold)
  end

  def setting_params
    @setting_params ||= params.require(:crm_ai_setting).permit(:enabled, :self_learning_enabled, :contact_memory_enabled,
                                                               :monthly_budget_cents, :alert_threshold_percent,
                                                               { ai_chain: %i[provider key_id model] },
                                                               *CrmAiSetting::AGENT_DEFAULT_ATTRIBUTES, *CrmAiSetting::WEB_SEARCH_ATTRIBUTES)
  end
end
