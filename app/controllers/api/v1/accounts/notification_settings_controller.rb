class Api::V1::Accounts::NotificationSettingsController < Api::V1::Accounts::BaseController
  # Part of the profile of the person, which every system opens.
  account_system :any
  before_action :set_user, :load_notification_setting

  def show; end

  def update
    update_flags
    @notification_setting.save!
    render action: 'show'
  end

  private

  def set_user
    @user = current_user
  end

  def load_notification_setting
    # A member without a setting (old data) gets the defaults instead of an error.
    @notification_setting = NotificationSetting.for_member(@user, Current.account)
    head :not_found if @notification_setting.blank?
  end

  def notification_setting_params
    params.require(:notification_settings).permit(selected_email_flags: [], selected_push_flags: [])
  end

  def update_flags
    @notification_setting.selected_email_flags = notification_setting_params[:selected_email_flags]
    @notification_setting.selected_push_flags = notification_setting_params[:selected_push_flags]
  end
end
