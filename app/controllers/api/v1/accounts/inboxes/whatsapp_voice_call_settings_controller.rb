# "Receber ligações" switch of a WhatsApp Cloud API inbox. Administrators only.
class Api::V1::Accounts::Inboxes::WhatsappVoiceCallSettingsController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    render json: settings_payload
  end

  def update
    @channel.update_receive_voice_calls!(ActiveModel::Type::Boolean.new.cast(params[:enabled]) == true)
    render json: settings_payload
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    @channel = @inbox.channel
    return if @channel.is_a?(Channel::Whatsapp) && @channel.provider == 'whatsapp_cloud'

    render json: { error: 'WhatsApp Cloud API inbox required' }, status: :unprocessable_entity
  end

  def settings_payload
    {
      enabled: @channel.receive_voice_calls?,
      embedded_signup: @channel.provider_config['source'] == 'embedded_signup',
      phone_number: @channel.phone_number,
      webhook_url: "#{ENV.fetch('FRONTEND_URL', '')}/webhooks/whatsapp/#{@channel.phone_number}"
    }
  end
end
