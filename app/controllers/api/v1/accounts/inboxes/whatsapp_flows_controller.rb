# "WhatsApp Flows" tab of a WhatsApp Cloud API inbox. Administrators only:
# list the Flows copied from Meta, sync them, open the preview and choose which
# answers are copied to the contact.
class Api::V1::Accounts::Inboxes::WhatsappFlowsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox
  before_action :fetch_flow, only: [:update, :preview]

  rescue_from Whatsapp::Flows::ApiClient::Error do |error|
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def index
    render json: list_payload(flows.ordered)
  end

  def sync
    render json: list_payload(Whatsapp::Flows::SyncService.new(@inbox).perform)
  end

  def preview
    preview = Whatsapp::Flows::ApiClient.new(@channel).preview(@flow.flow_id) || {}
    render json: { preview_url: preview['preview_url'], expires_at: preview['expires_at'] }
  end

  def update
    @flow.update!(contact_mapping: contact_mapping_params)
    render json: @flow.push_payload
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    @channel = @inbox.channel
    return if @channel.is_a?(Channel::Whatsapp) && @channel.provider == 'whatsapp_cloud'

    render json: { error: I18n.t('whatsapp_flows.errors.not_cloud_inbox') }, status: :unprocessable_entity
  end

  def fetch_flow
    @flow = flows.find(params[:id])
  end

  def flows
    WhatsappFlow.where(inbox_id: @inbox.id)
  end

  # Only fields the Flow has; empty choices are dropped.
  def contact_mapping_params
    raw = params[:contact_mapping]
    raw = raw.respond_to?(:to_unsafe_h) ? raw.to_unsafe_h : raw.to_h
    raw.to_h.transform_keys(&:to_s).transform_values(&:to_s).compact_blank.first(100).to_h
  end

  def list_payload(records)
    records = records.to_a
    {
      payload: records.map(&:push_payload),
      synced_at: records.filter_map(&:synced_at).max&.to_i,
      business_account_id: @channel.provider_config['business_account_id']
    }
  end
end
