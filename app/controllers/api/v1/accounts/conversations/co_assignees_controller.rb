# "Também atendem": people who answer a conversation next to its assignee.
# Only for a conversation a person is assigned to. With "Só o atribuído
# responde" on, only the people who answer it and administrators change the
# list (Conversations::ReplyRule); with it off, whoever can assign.
class Api::V1::Accounts::Conversations::CoAssigneesController < Api::V1::Accounts::Conversations::BaseController
  before_action -> { require_team_permission!('conversation_assign') }, only: [:update]
  before_action :ensure_person_assigned!, :ensure_change_allowed!, :validate_user_ids, only: [:update]

  def show
    @co_assignees = @conversation.co_assignees
  end

  def update
    @co_assignees = Conversations::CoAssigneesUpdate.new(conversation: @conversation, user: Current.user, user_ids: user_ids).perform
    render action: 'show'
  end

  private

  def ensure_person_assigned!
    return if @conversation.assignee_id.present?

    render json: { error: I18n.t('conversations.co_assignees.needs_assignee') }, status: :unprocessable_entity
  end

  def ensure_change_allowed!
    return if Conversations::ReplyRule.new(conversation: @conversation, user: Current.user).can_change_assignee?(@conversation.assignee_id)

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
