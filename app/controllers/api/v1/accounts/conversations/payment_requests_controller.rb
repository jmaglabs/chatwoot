# "Solicitar pagamento" (manual) in a conversation. Anyone who can reply to the
# conversation can send one; PaymentRequests::SendService validates and creates
# the message.
class Api::V1::Accounts::Conversations::PaymentRequestsController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  before_action -> { require_permission!('conversation_reply') }, only: [:create]
  before_action :ensure_reply_allowed!, only: [:create]
  rescue_from PaymentRequests::SendService::Error do |error|
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def show
    render json: PaymentRequests::SendService.status(@conversation)
  end

  def create
    @message = PaymentRequests::SendService.new(conversation: @conversation, user: Current.user || @resource, params: send_params).perform
    render 'api/v1/accounts/conversations/messages/create'
  end

  private

  def send_params
    params.permit(:amount_cents, :description, :due_date, :pix_code, :pix_key, :boleto_line, :payment_link)
  end
end
