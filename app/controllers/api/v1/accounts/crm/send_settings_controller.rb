# Account-wide "stop sending" settings for automated messages: exit keywords
# and the emergency pause. Administrators only.
#
# PATCH { crm_send_settings: { paused: true, pause_reason: '...' } } records who
# paused and when; paused: false lifts the pause (skipped bubbles stay skipped).
class Api::V1::Accounts::Crm::SendSettingsController < Api::V1::Accounts::BaseController
  before_action :fetch_settings

  def show; end

  def update
    @settings.assign_attributes(settings_params.slice(:opt_out_keywords, :opt_out_enabled))
    apply_pause
    pausing = @settings.paused_changed?
    return render_errors unless @settings.save

    log_pause_change if pausing
    render :show
  end

  private

  def fetch_settings
    @settings = CrmSendSetting.for(Current.account)
    authorize @settings
  end

  def settings_params
    params.require(:crm_send_settings).permit(:opt_out_enabled, :paused, :pause_reason, opt_out_keywords: [])
  end

  def apply_pause
    return @settings.pause_reason = settings_params[:pause_reason] if !settings_params.key?(:paused) && settings_params.key?(:pause_reason)
    return unless settings_params.key?(:paused)

    if ActiveModel::Type::Boolean.new.cast(settings_params[:paused])
      @settings.pause(user: Current.user, reason: settings_params[:pause_reason])
    else
      @settings.resume
    end
  end

  def log_pause_change
    Rails.logger.info(
      "[Crm::SendStop] account #{Current.account.id} automated sends #{@settings.paused? ? 'paused' : 'resumed'} by user #{Current.user&.id}"
    )
  end

  def render_errors
    render json: { message: @settings.errors.map(&:message).uniq.join(' '), attributes: @settings.errors.attribute_names },
           status: :unprocessable_entity
  end
end
