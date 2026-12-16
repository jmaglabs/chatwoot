class Api::V1::Accounts::ConversationRemindersController < Api::V1::Accounts::BaseController
  before_action :require_staff!

  def index
    @reminders = filtered_reminders.page(params[:page]).per(25)
  end

  private

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end

  def permitted_conversations
    @permitted_conversations ||= Conversations::PermissionFilterService.new(
      Current.account.conversations, current_user, Current.account
    ).perform
  end

  def base_reminders
    ConversationReminder.where(account_id: Current.account.id, conversation_id: permitted_conversations.select(:id))
                        .includes(:user, :created_by, conversation: [:contact, :inbox])
  end

  def filtered_reminders
    relation = if params[:scope] == 'created'
                 base_reminders.where(created_by_id: current_user.id)
               else
                 base_reminders.where(user_id: current_user.id)
               end
    if params[:status] == 'done'
      relation.finished.order(updated_at: :desc, id: :desc)
    else
      relation.pending.order(:remind_at, :id)
    end
  end
end
