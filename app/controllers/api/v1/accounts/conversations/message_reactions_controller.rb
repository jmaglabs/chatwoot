# The reaction of the team to a message of the customer: POST adds or changes it, DELETE removes it.
# Whoever can open the conversation can reply to it, and so react.
class Api::V1::Accounts::Conversations::MessageReactionsController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  before_action :require_staff!
  before_action -> { require_permission!('conversation_reply') }
  before_action :ensure_taken!

  rescue_from MessageReactions::Refused do |error|
    render json: { error: error.message }, status: :unprocessable_entity
  end

  def create
    service.react(params[:emoji].to_s)
    render_reactions
  end

  def destroy
    service.remove
    render_reactions
  end

  private

  # A reaction has an author of the team, not a bot.
  def require_staff!
    raise Pundit::NotAuthorizedError unless current_user.is_a?(User) && Current.account_user.present?
  end

  def message
    @message ||= @conversation.messages.find(params[:message_id])
  end

  def service
    MessageReactions::SendService.new(message: message, user: current_user)
  end

  def render_reactions
    message.reactions.reset
    render json: { message_id: message.id, conversation_id: @conversation.display_id, reactions: message.reactions_data }
  end
end
