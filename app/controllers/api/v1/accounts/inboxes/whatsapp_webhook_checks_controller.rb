# Settings › Inbox › Conexão e segurança › Verificar webhook (JMAG Labs fork). Administrators only, WhatsApp Cloud only.
#
# GET /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_webhook_check[?live=true]
# Without live it only reads what this server saw (Whatsapp::WebhookActivity). live=true ("Testar agora") also asks Meta,
# read only: no message is sent and no token or secret is returned (Whatsapp::WebhookCheckService).
class Api::V1::Accounts::Inboxes::WhatsappWebhookChecksController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  def show
    live = ActiveModel::Type::Boolean.new.cast(params[:live]) == true
    response.headers['Cache-Control'] = 'no-store'
    render json: Whatsapp::WebhookCheckService.new(@inbox.channel).perform(live: live)
  end

  private

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    channel = @inbox.channel
    return if channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    render json: { error: 'Webhook check only available for WhatsApp Cloud API channels' }, status: :bad_request
  end
end
