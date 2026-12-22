# Saved views of the leads page ("Visões salvas"):
#   GET    index   - own views and the shared ones, by name
#   POST   create  - name, filters and shared
#   PATCH  update  - by who saved it or an administrator
#   DELETE destroy - by who saved it or an administrator
class Api::V1::Accounts::Crm::LeadViewsController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :crm_leads

  rescue_from ActiveRecord::RecordInvalid, with: :render_view_invalid
  before_action :fetch_view, only: [:update, :destroy]

  def index
    authorize CrmLeadView, :index?
    views = account_views.visible_to(current_user).includes(:user).ordered
    render json: { payload: views.map { |view| view_json(view) } }
  end

  def create
    authorize CrmLeadView, :create?
    view = account_views.new(user: current_user)
    view.update!(view_params)
    render json: view_json(view), status: :created
  end

  def update
    authorize @view, :update?
    @view.update!(view_params)
    render json: view_json(@view)
  end

  def destroy
    authorize @view, :destroy?
    @view.destroy!
    head :no_content
  end

  private

  def account_views
    CrmLeadView.where(account_id: Current.account.id)
  end

  def fetch_view
    @view = account_views.visible_to(current_user).find(params[:id])
  end

  def view_params
    params.permit(:name, :shared, filters: CrmLeadView::FILTER_VALUES.keys)
  end

  def view_json(view)
    view.as_json_data.merge(can_manage: policy(view).update?)
  end

  def render_view_invalid(exception)
    render json: { message: exception.record.errors.map(&:message).uniq.join(' ') }, status: :unprocessable_content
  end
end
