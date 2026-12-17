# "Receber ligações" and "Fazer ligações" switches of a WhatsApp Cloud API inbox. Administrators only.
class Api::V1::Accounts::Inboxes::WhatsappVoiceCallSettingsController < Api::V1::Accounts::BaseController
  requires_account_module :whatsapp_calls
  before_action :fetch_inbox

  def show
    render json: settings_payload
  end

  def update
    @channel.update_receive_voice_calls!(boolean_param(:enabled)) if params.key?(:enabled)
    @channel.update_make_voice_calls!(boolean_param(:outbound_enabled)) if params.key?(:outbound_enabled)
    render json: settings_payload
  end

  private

  def boolean_param(key)
    ActiveModel::Type::Boolean.new.cast(params[key]) == true
  end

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
      outbound_enabled: @channel.make_voice_calls?,
      embedded_signup: @channel.provider_config['source'] == 'embedded_signup',
      phone_number: @channel.phone_number,
      webhook_url: "#{ENV.fetch('FRONTEND_URL', '')}/webhooks/whatsapp/#{@channel.phone_number}"
    }
  end
end
