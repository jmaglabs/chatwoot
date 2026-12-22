# Settings › Inbox › Conexão e segurança › Verificar webhook (JMAG Labs fork). Administrators only, WhatsApp Cloud only.
#
# GET /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_webhook_check[?live=true]
# Without live it only reads what this server saw (Whatsapp::WebhookActivity). live=true ("Testar agora") also asks Meta,
# read only: no message is sent and no token or secret is returned (Whatsapp::WebhookCheckService). live=true runs at most
# once every 30 s per inbox; sooner it answers 429 too_many_checks with retry_after (seconds).
class Api::V1::Accounts::Inboxes::WhatsappWebhookChecksController < Api::V1::Accounts::BaseController
  before_action :fetch_inbox

  # "Testar agora" asks Meta several times: at most once every LIVE_INTERVAL per inbox, for everyone.
  LIVE_INTERVAL = 30.seconds

  def show
    live = ActiveModel::Type::Boolean.new.cast(params[:live]) == true
    response.headers['Cache-Control'] = 'no-store'
    return render_too_many_checks if live && !take_live_slot

    render json: Whatsapp::WebhookCheckService.new(@inbox.channel).perform(live: live)
  end

  private

  def take_live_slot
    Redis::Alfred.set(live_lock_key, Time.current.to_i, nx: true, ex: LIVE_INTERVAL.to_i)
  end

  def render_too_many_checks
    wait = Redis::Alfred.ttl(live_lock_key).to_i
    wait = LIVE_INTERVAL.to_i unless wait.positive?
    response.headers['Retry-After'] = wait.to_s
    render json: { error: 'too_many_checks', retry_after: wait }, status: :too_many_requests
  end

  def live_lock_key
    format(Redis::Alfred::WHATSAPP_WEBHOOK_CHECK_LOCK, channel_id: @inbox.channel_id)
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    authorize @inbox, :update?
    channel = @inbox.channel
    return if channel.is_a?(Channel::Whatsapp) && channel.provider == 'whatsapp_cloud'

    render json: { error: 'Webhook check only available for WhatsApp Cloud API channels' }, status: :bad_request
  end
end
