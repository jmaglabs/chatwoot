# "Ver detalhes da mensagem". Quem vê a conversa (administrador, agente da caixa
# ou da equipe) vê os detalhes; o acesso à conversa é conferido a cada pedido
# (BaseController). Robôs e tokens de agente bot não usam esta rota.
class Api::V1::Accounts::Conversations::MessageDetailsController < Api::V1::Accounts::Conversations::BaseController
  before_action :require_staff!

  def show
    message = @conversation.messages.where.not(message_type: :activity).find(params[:id])
    render json: Messages::DetailsBuilder.new(message).perform
  end

  private

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end
end
