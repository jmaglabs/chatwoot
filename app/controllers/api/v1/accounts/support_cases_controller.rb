class Api::V1::Accounts::SupportCasesController < Api::V1::Accounts::BaseController
  requires_account_module :support_cases
  before_action :require_staff!
  before_action :find_support_case, only: [:show, :resolve]

  def index
    @support_cases = filtered_cases
                     .includes(:conversation)
                     .order(created_at: :desc, id: :desc).page(params[:page]).per(25)
  end

  def show; end

  def create
    conversation = permitted_conversations.find_by!(display_id: create_params[:conversation_id])
    @support_case = SupportCase.create!(conversation: conversation, opened_by: current_user, **create_params.except(:conversation_id))
  end

  def resolve
    @support_case.resolve!(resolution: params.permit(:resolution).require(:resolution), user: current_user)
    render :show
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

  def support_cases
    SupportCase.where(conversation_id: permitted_conversations.select(:id))
  end

  def filtered_cases
    relation = params[:status] == 'resolved' ? support_cases.resolved : support_cases.open
    return relation if params[:conversation_id].blank?

    relation.where(conversation: permitted_conversations.find_by!(display_id: params[:conversation_id]))
  end

  def find_support_case
    @support_case = support_cases.includes(:conversation).find(params[:id])
  end

  def create_params
    params.require(:support_case).permit(:conversation_id, :title, :details)
  end
end
