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
    flows = WhatsappFlow.where(account_id: Current.account.id, inbox_id: names.keys).includes(:lead_rules).ordered.to_a

    render json: {
      payload: flows.map { |flow| flow.admin_payload.merge(inbox_name: names[flow.inbox_id]) },
      inboxes: inboxes.map { |inbox| inbox_payload(inbox, flows) }
    }
  end

  private

  def cloud_inboxes
    Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).order(:name, :id)
           .select { |inbox| inbox.channel.provider == 'whatsapp_cloud' }
  end

  def inbox_payload(inbox, flows)
    {
      id: inbox.id,
      name: inbox.name,
      phone_number: inbox.channel.phone_number,
      business_account_id: inbox.channel.provider_config['business_account_id'],
      meta_token_rejected: inbox.channel.meta_token_rejected?,
      synced_at: flows.select { |flow| flow.inbox_id == inbox.id }.filter_map(&:synced_at).max&.to_i
    }
  end
end
