# Video call room of a conversation (see ConversationVideoCall). Only people who can see the
# conversation get here (BaseController authorizes the conversation).
class Api::V1::Accounts::Conversations::VideoCallsController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  before_action :require_staff!
  before_action -> { require_permission!('call_make') }, only: [:create, :send_link]
  before_action :ensure_taken!, only: [:create, :send_link]
  before_action :ensure_not_blacklisted, only: [:create, :send_link]
  before_action :find_open_call, only: [:send_link, :destroy]

  def show
    call = calls.open_now.order(:id).last
    render json: { payload: call&.payload, can_reply: @conversation.can_reply?, blocked_reason: room.blocked_reason }
  end

  def create
    call, created = room.start!
    render json: { payload: call.reload.payload, created: created, can_reply: @conversation.can_reply? }
  end

  def send_link
    sent = room.send_link!(@call)
    render json: { payload: @call.reload.payload, sent: sent, can_reply: @conversation.can_reply? }
  end

  def destroy
    render json: { payload: room.finish!(@call, reason: 'hangup').payload }
  end

  private

  def require_staff!
    raise Pundit::NotAuthorizedError unless current_user.is_a?(User) && Current.account_user.present?
  end

  def ensure_not_blacklisted
    reason = room.blocked_reason
    render json: { error: I18n.t('contact_blacklist.errors.call'), blocked_reason: reason }, status: :unprocessable_entity if reason
  end

  def calls
    ConversationVideoCall.where(conversation: @conversation)
  end

  def find_open_call
    @call = calls.live.order(:id).last
    render json: { error: 'no_open_call' }, status: :not_found if @call.blank?
  end

  def room
    @room ||= ConversationVideoCalls::RoomService.new(conversation: @conversation, user: current_user)
  end
end
