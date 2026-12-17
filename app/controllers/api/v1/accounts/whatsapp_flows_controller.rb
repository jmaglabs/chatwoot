# Flows of every WhatsApp Cloud API inbox of the account, for the "answered a
# WhatsApp Flow" lead rule. Administrators only, like the lead rules.
class Api::V1::Accounts::WhatsappFlowsController < Api::V1::Accounts::BaseController
  requires_account_module :whatsapp_flows
  def index
    authorize CrmLeadRule, :index?
    flows = WhatsappFlow.where(account_id: Current.account.id).includes(:inbox).ordered
    payload = flows.map { |flow| flow.push_payload.slice(:id, :inbox_id, :flow_id, :name, :status).merge(inbox_name: flow.inbox.name) }
    render json: { payload: payload }
  end
end
