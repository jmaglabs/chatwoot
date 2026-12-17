# "Send history" of the Meta Conversions API on the Meta page. Administrators only.
#
# GET  crm/meta_connection/events?status=failed&meta_event=Purchase&page=2
# POST crm/meta_connection/events/:id/resend -> sends a failed (or fixable skipped) event again
class Api::V1::Accounts::Crm::MetaConversionEventsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25

  before_action :fetch_connection

  def index
    scope = filtered_events
    @total = scope.count
    @page = [params[:page].to_i, 1].max
    @per_page = PER_PAGE
    @events = scope.recent_first.includes(:contact, :ad).offset((@page - 1) * PER_PAGE).limit(PER_PAGE)
  end

  def resend
    @event = account_events.find(params[:id])
    unless @event.manual_retry_allowed?
      return render json: { message: CrmMetaConnection.error_text(:retry_not_allowed) }, status: :unprocessable_entity
    end

    @event.retry!
    render :event
  end

  private

  def fetch_connection
    @connection = CrmMetaConnection.for(Current.account)
    authorize @connection, action_name == 'index' ? :show? : :update?
  end

  def account_events
    CrmConversionEvent.where(account_id: Current.account.id)
  end

  def filtered_events
    scope = account_events
    scope = scope.where(status: params[:status]) if CrmConversionEvent::STATUSES.include?(params[:status])
    scope = scope.where(meta_event: params[:meta_event]) if MetaCapi::Events.valid?(params[:meta_event])
    scope
  end
end
