# "Minhas avaliações" of the Visão geral. Always the signed-in person, whatever is sent: their own ratings,
# for administrators, and for attendants when the administrator shares them ("Cada atendente vê o próprio
# resumo"). available: false when there is nothing to show to this person.
#   GET /crm/my_evaluations ?page=1
class Api::V1::Accounts::Crm::MyEvaluationsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents

  def show
    return render json: { available: false } unless visible?

    render json: Crm::Ai::MyEvaluations.new(Current.account, Current.user).payload(params[:page])
  end

  private

  def visible?
    return false if Current.account_user.blank?

    setting = CrmAiAuditSetting.for(Current.account)
    return false unless Current.account_user.administrator? || setting.share_with_agents?

    setting.enabled? || CrmAiAuditReview.exists?(account_id: Current.account.id, agent_id: Current.user.id, handled_by: 'human')
  end
end
