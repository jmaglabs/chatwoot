# Edits the WhatsApp business profile (picture, about, description, address, email, websites, category) of a
# WhatsApp Cloud API inbox, from Settings › Inbox › Account health. Administrators only.
#
# PATCH /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_business_profile (multipart, only the changed fields)
# The answer is 200 also when Meta refuses something: { saved: [], failed: [{ field, message }], business_profile: {} }.
class Api::V1::Accounts::Inboxes::WhatsappBusinessProfilesController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def update
    fields = profile_params
    if fields.empty? && params[:picture].blank?
      return render json: { error: I18n.t('whatsapp_business_profile.errors.no_changes') }, status: :unprocessable_entity
    end

    result = Whatsapp::BusinessProfiles::UpdateService.new(@inbox.channel, fields, picture: params[:picture].presence).perform
    Rails.logger.info("[WHATSAPP PROFILE] inbox_id=#{@inbox.id} user_id=#{Current.user.id} saved=#{result[:saved].join(',')} " \
                      "failed=#{result[:failed].pluck(:field).join(',')}")
    render json: result
  end

  private

  def profile_params
    params.permit(:about, :address, :description, :email, :vertical, websites: []).to_h
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    channel = @inbox.channel
    return if channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    render json: { error: I18n.t('whatsapp_business_profile.errors.not_cloud_inbox') }, status: :unprocessable_entity
  end
end
