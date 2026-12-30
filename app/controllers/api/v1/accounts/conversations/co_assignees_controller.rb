# "Também atendem": people who answer a conversation next to its assignee.
# Only for a conversation a person is assigned to. With "Só o atribuído
# responde" on, only the responsible person and administrators change the list
# (Conversations::ReplyRule), and who they add is invited and answers after
# accepting (Conversations::Invitations); with it off, or with the access token
# of an administrator, whoever can assign adds people directly.
class Api::V1::Accounts::Conversations::CoAssigneesController < Api::V1::Accounts::Conversations::BaseController
  include ReplyRuleGuard

  before_action -> { require_team_permission!('conversation_assign') }, only: [:update]
  before_action :ensure_person_assigned!, :ensure_change_allowed!, :validate_user_ids, only: [:update]

  rescue_from Conversations::Invitations::Error do |error|
    render json: { error: error.message, reason: error.key }, status: :unprocessable_content
  end

  def show
    @co_assignees = @conversation.co_assignees
  end

  def update
    if reply_rule.enabled? && !admin_access_token?
      update_by_invitation
    else
      Conversations::CoAssigneesUpdate.new(conversation: @conversation, user: Current.user, user_ids: user_ids).perform
    end
    @co_assignees = @conversation.co_assignees.reload
    render action: 'show'
  end

  private

  def reply_rule
    @reply_rule ||= Conversations::ReplyRule.new(conversation: @conversation, user: Current.user)
  end

  def update_by_invitation
    current = @conversation.co_assignees.to_a
    asked = Current.account.users.where(id: user_ids - [@conversation.assignee_id]).to_a
    invitations = Conversations::Invitations.new(conversation: @conversation, user: Current.user)
    (current - asked).each { |person| invitations.remove!(person) }
    invited = asked - current - @conversation.invited_people.to_a
    invitations.invite!(invited) if invited.any?
  end

  def ensure_person_assigned!
    return if @conversation.assignee_id.present?

    render json: { error: I18n.t('conversations.co_assignees.needs_assignee') }, status: :unprocessable_entity
  end

  def ensure_change_allowed!
    return if reply_rule.manages?

    render json: { error: I18n.t('conversations.co_assignees.change_refused', name: @conversation.assignee&.name.to_s) },
           status: :forbidden
  end

  def validate_user_ids
    invalid = user_ids - [@conversation.assignee_id] - @conversation.inbox.assignable_agents.map(&:id)
    return if invalid.empty?

    render json: { error: I18n.t('conversations.co_assignees.invalid_people') }, status: :unprocessable_entity
  end

  def user_ids
    @user_ids ||= Array(params[:user_ids]).map(&:to_i)
  end
end
