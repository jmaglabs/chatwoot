# Requests of the data subject (LGPD): access, correction, anonymization and
# portability, with the 15-day deadline. Administrators only. No delete: the
# record proves that the request was answered.
class Api::V1::Accounts::Lgpd::RequestsController < Api::V1::Accounts::BaseController
  LIMIT = 200

  before_action { authorize :lgpd, :manage? }
  before_action :fetch_request, only: [:update]

  def index
    scope = LgpdRequest.where(account_id: Current.account.id).includes(:created_by)
    scope = scope.where(status: LgpdRequest::OPEN_STATUSES) if params[:status] == 'open'
    today = Time.zone.today
    render json: { payload: scope.ordered.limit(LIMIT).map { |item| item.as_payload(today) },
                   open_count: LgpdRequest.where(account_id: Current.account.id, status: LgpdRequest::OPEN_STATUSES).count,
                   overdue_count: LgpdRequest.where(account_id: Current.account.id, status: LgpdRequest::OPEN_STATUSES)
                                             .where(due_on: ...today).count }
  end

  def create
    @request = LgpdRequest.new(request_params.merge(account_id: Current.account.id, created_by: Current.user))
    @request.received_on ||= Time.zone.today
    save_and_render(:created)
  end

  def update
    @request.assign_attributes(request_params.except(:contact_id))
    save_and_render(:ok)
  end

  private

  def fetch_request
    @request = LgpdRequest.find_by!(account_id: Current.account.id, id: params[:id])
  end

  def request_params
    params.require(:lgpd_request).permit(:kind, :status, :received_on, :notes, :contact_id)
  end

  def save_and_render(status)
    if @request.save
      render json: @request.as_payload, status: status
    else
      render json: { message: @request.errors.full_messages.join(' '), attributes: @request.errors.attribute_names },
             status: :unprocessable_entity
    end
  end
end
