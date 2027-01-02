# Requests of the data subject (LGPD, Art. 18), with the 15-day deadline
# counted in the day of the person who looks (?timezone=America/Sao_Paulo),
# else in the reporting time zone of the account. Administrators only. No delete: the
# record proves that the request was answered.
class Api::V1::Accounts::Lgpd::RequestsController < Api::V1::Accounts::BaseController
  LIMIT = 200

  # The privacy of the company's data, whatever the system.
  account_system :any
  before_action { authorize :lgpd, :manage? }
  before_action :fetch_request, only: [:update]

  def index
    scope = LgpdRequest.where(account_id: Current.account.id).includes(:created_by)
    scope = scope.where(status: LgpdRequest::OPEN_STATUSES) if params[:status] == 'open'
    today = local_today
    render json: { payload: scope.ordered.limit(LIMIT).map { |item| item.as_payload(today) },
                   open_count: LgpdRequest.where(account_id: Current.account.id, status: LgpdRequest::OPEN_STATUSES).count,
                   overdue_count: LgpdRequest.where(account_id: Current.account.id, status: LgpdRequest::OPEN_STATUSES)
                                             .where(due_on: ...today).count }
  end

  def create
    @request = LgpdRequest.new(request_params.merge(account_id: Current.account.id, created_by: Current.user))
    @request.received_on ||= local_today
    save_and_render(:created)
  end

  def update
    @request.assign_attributes(request_params.except(:contact_id))
    save_and_render(:ok)
  end

  private

  def local_today
    zone = ActiveSupport::TimeZone[params[:timezone].to_s] if params[:timezone].present?
    zone ||= ActiveSupport::TimeZone[Current.account.reporting_timezone.to_s] if Current.account.reporting_timezone.present?
    (zone || Time.zone).today
  end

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
