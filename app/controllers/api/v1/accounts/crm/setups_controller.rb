# "Configuração inicial" of the account: whether it still opens by itself and
# what is already done (inboxes, AI keys, monthly limit, AI agents), and the
# administrator's answer when finishing or skipping it. Administrators only.
class Api::V1::Accounts::Crm::SetupsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  before_action :authorize_setup

  def show
    render json: summary
  end

  def update
    ending = params.require(:status).to_s
    return render json: { error: 'Invalid status' }, status: :unprocessable_entity unless Account::CRM_SETUP_ENDINGS.include?(ending)

    Current.account.finish_crm_setup!(ending, Current.user)
    render json: summary
  end

  private

  def authorize_setup
    authorize CrmAiSetting, action_name == 'show' ? :show? : :update?
  end

  def summary
    account = Current.account
    {
      status: account.crm_setup_status,
      inboxes: account.inboxes.order(:id).map { |inbox| { id: inbox.id, name: inbox.name, channel_type: inbox.channel_type } },
      ai_providers: Crm::Ai::AccountProvider.ready_providers(account),
      monthly_budget_cents: CrmAiSetting.for(account).monthly_budget_cents,
      ai_agents_count: CrmAiAgent.where(account_id: account.id).count
    }
  end
end
