# Flows of every WhatsApp Cloud API inbox of the account: the "Flows do
# WhatsApp" screen (settings) and the "answered a WhatsApp Flow" lead rule.
# Administrators only. Actions on one Flow (sync, create, publish...) use the
# inbox routes (Api::V1::Accounts::Inboxes::WhatsappFlowsController).
class Api::V1::Accounts::WhatsappFlowsController < Api::V1::Accounts::BaseController
  requires_account_module :whatsapp_flows
  def index
    authorize CrmLeadRule, :index?
    inboxes = cloud_inboxes
    names = inboxes.to_h { |inbox| [inbox.id, inbox.name] }
    all_flows = WhatsappFlow.where(account_id: Current.account.id, inbox_id: names.keys)
    flows = all_flows.visible.includes(:lead_rules).ordered
    synced_at = all_flows.group(:inbox_id).maximum(:synced_at)

    render json: {
      payload: flows.map { |flow| flow.admin_payload.merge(inbox_name: names[flow.inbox_id]) },
      inboxes: inboxes.map { |inbox| inbox_payload(inbox, synced_at[inbox.id]) }
    }
  end

  private

  def cloud_inboxes
    Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).order(:name, :id)
           .select { |inbox| inbox.channel.provider == 'whatsapp_cloud' }
  end

  def inbox_payload(inbox, synced_at)
    {
      id: inbox.id,
      name: inbox.name,
      phone_number: inbox.channel.phone_number,
      meta_token_rejected: inbox.channel.meta_token_rejected?,
      synced_at: synced_at&.to_i
    }
  end
end
