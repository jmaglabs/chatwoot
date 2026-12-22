# Open leads that already have a won card: the count, and the button that makes
# them customers after the administrator confirms. Administrators only.
class Api::V1::Accounts::Crm::WonCardLeadsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_leads
  before_action { authorize CrmLeadMark, :convert_won_cards? }

  def show
    render json: { count: Crm::Leads::WonCardLeads.new(Current.account).count }
  end

  def create
    Crm::Leads::ConvertWonCardLeadsJob.perform_later(Current.account, Current.user)
    head :accepted
  end
end
