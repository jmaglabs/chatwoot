# JMAG Labs fork: one WhatsApp secret of an inbox, fetched only when an administrator clicks the eye or Copy
# on Settings › Inbox › Configuration. The inbox API never sends these values. This answer is not cached,
# the value is never logged, and the audit log keeps only who revealed which field and when.
#
# GET /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_secret?field=webhook_verify_token|api_key|app_secret
class Api::V1::Accounts::Inboxes::WhatsappSecretsController < Api::V1::Accounts::BaseController
  FIELDS = %w[webhook_verify_token api_key app_secret].freeze

  before_action :ensure_administrator
  before_action :fetch_inbox

  def show
    field = params[:field].to_s
    value = secret_value(field) if FIELDS.include?(field)
    return head :not_found if value.blank?

    AuditLogs::Recorder.whatsapp_secret_revealed(@inbox, current_user, field, request.remote_ip)
    response.headers['Cache-Control'] = 'no-store'
    render json: { field: field, value: value }
  end

  private

  def ensure_administrator
    return if Current.account_user&.administrator?

    render json: { error: 'Only administrators can see the WhatsApp secrets' }, status: :forbidden
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    @channel = @inbox.channel
    head :not_found unless @channel.is_a?(Channel::Whatsapp) && !@channel.whatsapp_web?
  end

  # The verify token is the Super Admin one, the same for every WhatsApp Cloud number. The access token and the
  # app secret are the ones typed on a manual inbox: Embedded Signup inboxes do not show them.
  def secret_value(field)
    return (Channel::Whatsapp.global_webhook_verify_token if cloud?) if field == 'webhook_verify_token'
    return if embedded_signup?
    return if field == 'app_secret' && !cloud?

    @channel.provider_config.to_h[field]
  end

  def cloud?
    @channel.provider == 'whatsapp_cloud'
  end

  def embedded_signup?
    @channel.provider_config.to_h['source'] == 'embedded_signup'
  end
end
