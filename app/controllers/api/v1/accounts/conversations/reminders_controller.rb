class Api::V1::Accounts::Conversations::RemindersController < Api::V1::Accounts::Conversations::BaseController
  before_action :require_staff!
  before_action :find_reminder, only: [:update, :destroy, :complete]

  def index
    pending = conversation_reminders.pending.includes(:user, :created_by).order(:remind_at, :id).limit(50).to_a
    finished = conversation_reminders.finished.includes(:user, :created_by).order(updated_at: :desc, id: :desc).limit(50).to_a
    @reminders = (pending + finished).first(50)
  end

  def create
    @reminder = conversation_reminders.new(reminder_params)
    @reminder.account = @conversation.account
    @reminder.created_by = current_user
    @reminder.armed_at = Time.current
    @reminder.save!
    render :show
  end

  def update
    return render_could_not_create_error(I18n.t('errors.conversation_reminder.not_editable')) unless @reminder.pending?

    @reminder.update!(reminder_params)
    render :show
  end

  def complete
    return render_could_not_create_error(I18n.t('errors.conversation_reminder.not_editable')) unless @reminder.pending?

    @reminder.update!(status: :done, completed_at: Time.current)
    render :show
  end

  def destroy
    @reminder.destroy!
    head :ok
  end

  private

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end

  def conversation_reminders
    @conversation.reminders
  end

  def find_reminder
    @reminder = conversation_reminders.find(params[:id])
    raise Pundit::NotAuthorizedError unless @reminder.manageable_by?(current_user, Current.account_user)
  end

  def reminder_params
    params.require(:conversation_reminder).permit(:user_id, :remind_at, :note, :cancel_on_reply)
  end
end
