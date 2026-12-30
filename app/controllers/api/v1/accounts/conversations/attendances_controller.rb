# Who answers a conversation, from the conversation itself ("Só o atribuído responde",
# Conversations::ReplyRule):
#   transfer  passes it on to a person (assignee_id) or a team (team_id), with an optional private note
#   invite    asks colleagues (user_ids) to answer it together, with an optional private note
#   remove    takes a guest out, or an invitation back (user_id)
#   leave     the guest stops answering it
# The first three are for the responsible person and administrators. Answers with the conversation; what
# cannot be done comes as { error: text, reason: key }.
class Api::V1::Accounts::Conversations::AttendancesController < Api::V1::Accounts::Conversations::BaseController
  before_action -> { require_team_permission!('conversation_assign') }, except: [:leave]
  before_action :ensure_manages!, except: [:leave]

  rescue_from Conversations::Invitations::Error, Crm::AttendanceHandover::Error do |error|
    render json: { error: error.message, reason: error.key }, status: :unprocessable_content
  end

  def transfer
    assignee = Current.account.users.find(params[:assignee_id]) if params[:assignee_id].present?
    team = Current.account.teams.find(params[:team_id]) if params[:team_id].present?
    Crm::AttendanceHandover.new(conversation: @conversation, user: Current.user)
                           .transfer!(assignee: assignee, team: team, note: params[:note], reopen: false)
    render_conversation
  end

  def invite
    people = Current.account.users.where(id: Array(params[:user_ids])).to_a
    invitations.invite!(people, note: params[:note])
    render_conversation
  end

  def remove
    invitations.remove!(Current.account.users.find(params[:user_id]))
    render_conversation
  end

  def leave
    invitations.leave!
    render_conversation
  end

  private

  def ensure_manages!
    return if Current.user.is_a?(User) && Conversations::ReplyRule.new(conversation: @conversation, user: Current.user).manages?

    render json: { error: I18n.t('conversations.reply_rule.assignee_change_refused', name: @conversation.assignee&.name.to_s),
                   reason: 'assignee_change_refused' }, status: :forbidden
  end

  def invitations
    Conversations::Invitations.new(conversation: @conversation, user: Current.user)
  end

  def render_conversation
    @conversation.reload
    render 'api/v1/accounts/conversations/show'
  end
end
