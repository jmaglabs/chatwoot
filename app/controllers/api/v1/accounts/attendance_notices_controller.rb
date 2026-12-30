# The windows that tell a person about who answers a conversation (ConversationAttendanceNotice): only
# their own ones, still not read. The invitations are answered with accept or refuse; the others are
# closed (ids) once read.
class Api::V1::Accounts::AttendanceNoticesController < Api::V1::Accounts::BaseController
  LIMIT = 100

  before_action :fetch_invite, only: [:accept, :refuse]

  rescue_from Conversations::Invitations::Error do |error|
    render json: { error: error.message, reason: error.key }, status: :unprocessable_content
  end

  def index
    @notices = notices.standing.order(:id).limit(LIMIT)
                      .includes(:note_message, { actor: { avatar_attachment: :blob } }, conversation: [:contact, :inbox, :assignee, :team]).to_a
    @open_ids = visible_conversation_ids
  end

  def close
    notices.standing.where(id: Array(params[:ids])).where.not(kind: 'invite').find_each(&:close!)
    head :no_content
  end

  def accept
    invitations.accept!(@invite)
    render json: { conversation_id: @invite.conversation.display_id }
  end

  def refuse
    invitations.refuse!(@invite)
    head :no_content
  end

  private

  def notices
    ConversationAttendanceNotice.where(account_id: Current.account.id, user_id: Current.user.id)
  end

  def fetch_invite
    @invite = notices.where(kind: 'invite').find(params[:id])
  end

  def invitations
    Conversations::Invitations.new(conversation: @invite.conversation, user: Current.user)
  end

  # Who left a conversation, or was only invited to it, may not open it.
  def visible_conversation_ids
    scope = Current.account.conversations.where(id: @notices.map(&:conversation_id))
    Conversations::PermissionFilterService.new(scope, Current.user, Current.account).perform.pluck(:id).to_set
  end
end
