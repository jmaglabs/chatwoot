# Configurações > Funções: the roles the account creates for its team (administrators only).
class Api::V1::Accounts::CustomRolesController < Api::V1::Accounts::BaseController
  FIXED_AGENT = 'agent'.freeze

  # The people of the account and their access belong to every system.
  account_system :any
  before_action :check_authorization
  before_action :fetch_custom_role, only: [:update, :destroy]

  def index
    @custom_roles = custom_roles.order_by_name
    @people_count = Current.account.account_users.where.not(custom_role_id: nil).group(:custom_role_id).count
  end

  def create
    @custom_role = custom_roles.create!(custom_role_params)
    render :show
  end

  def update
    @custom_role.update!(custom_role_params)
    render :show
  end

  # In use: replacement_role says where its people go, 'agent' (the fixed role) or the id of another role.
  def destroy
    return render_role_in_use if replacement.blank? && @custom_role.account_users.exists?

    @custom_role.replace_with!(replacement_role)
    head :ok
  end

  private

  def custom_roles
    Current.account.custom_roles
  end

  def fetch_custom_role
    @custom_role = custom_roles.find(params[:id])
  end

  def replacement
    params[:replacement_role].to_s
  end

  def replacement_role
    return if replacement.blank? || replacement == FIXED_AGENT

    custom_roles.where.not(id: @custom_role.id).find(replacement)
  end

  def render_role_in_use
    render json: { error: I18n.t('errors.custom_role.in_use') }, status: :unprocessable_content
  end

  def custom_role_params
    params.require(:custom_role).permit(:name, :description, permissions: [])
  end
end
