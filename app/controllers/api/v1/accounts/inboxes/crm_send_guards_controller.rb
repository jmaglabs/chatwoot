# Safety brakes of one inbox for automated messages. Administrators only.
class Api::V1::Accounts::Inboxes::CrmSendGuardsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    @guard = current_guard
  end

  def update
    @guard = current_guard
    @guard.assign_attributes(guard_params)
    return render :show if @guard.save

    render json: { message: @guard.errors.map(&:message).uniq.join(' '), attributes: @guard.errors.attribute_names },
           status: :unprocessable_entity
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :crm_send_guard?
  end

  # Inboxes without saved brakes show the defaults (all off).
  def current_guard
    @inbox.crm_send_guard || CrmSendGuard.new(inbox: @inbox, account: Current.account)
  end

  def guard_params
    params.require(:crm_send_guard).permit(
      :enabled, :min_interval_seconds, :random_delay_min_seconds, :random_delay_max_seconds,
      :window_start, :window_end, :timezone, :hourly_cap, :daily_cap, :max_bubble_chars, window_days: []
    )
  end
end
