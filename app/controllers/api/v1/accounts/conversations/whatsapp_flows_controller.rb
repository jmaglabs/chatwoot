# "Enviar Flow" in a conversation of a WhatsApp Cloud API inbox. Anyone who can
# reply to the conversation can send one of its published Flows.
class Api::V1::Accounts::Conversations::WhatsappFlowsController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  requires_account_module :whatsapp_flows
  before_action -> { require_permission!('conversation_reply') }, only: [:create]
  before_action :ensure_reply_allowed!, only: [:create]
  rescue_from Whatsapp::Flows::SendService::Error do |error|
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def index
    flows = WhatsappFlow.where(inbox_id: @conversation.inbox_id).sendable.ordered
    render json: {
      can_reply: @conversation.can_reply?,
      payload: flows.map { |flow| flow.push_payload.slice(:id, :flow_id, :name, :status, :categories, :screens) }
    }
  end

  def create
    @message = Whatsapp::Flows::SendService.new(conversation: @conversation, user: Current.user || @resource, params: send_params).perform
    render 'api/v1/accounts/conversations/messages/create'
  end

  private

  def send_params
    params.permit(:whatsapp_flow_id, :header, :body, :footer, :cta, :screen, data: {})
  end
end
