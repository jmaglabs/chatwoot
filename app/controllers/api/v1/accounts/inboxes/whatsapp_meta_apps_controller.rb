# App da Meta (App ID) of a WhatsApp Cloud inbox (JMAG Labs fork). Settings › Inbox › Conexão e segurança.
# Administrators only, WhatsApp Cloud only, never cached.
#
# GET   /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_meta_app
#   { app_id, app_name, source (installation | saved | token), editable, secret_configured, token_app }
#   token_app: the app of the inbox token, when it is not the saved one.
# PATCH /api/v1/accounts/:account_id/inboxes/:inbox_id/whatsapp_meta_app  { app_id, app_secret? }
#   With app_secret, it is saved only when Meta confirms it belongs to app_id (app token app_id|secret). Otherwise
#   422 secret_mismatch with the app and, when found, the subscribed app of the WhatsApp account it belongs to.
#   Without app_secret, saves the App ID and tells whether the saved secret belongs to it.
# No secret is ever returned or logged (Whatsapp::MetaAppIdentity).
class Api::V1::Accounts::Inboxes::WhatsappMetaAppsController < Api::V1::Accounts::BaseController
  before_action :ensure_administrator
  before_action :fetch_inbox

  def show
    render json: payload
  end

  def update
    return render_error('not_editable', :bad_request) if identity.embedded?

    app_id = params[:app_id].to_s.strip
    return render_error('invalid_app_id', :unprocessable_entity) unless Whatsapp::MetaAppIdentity.valid_app_id?(app_id)

    secret = params[:app_secret].to_s.strip.presence
    secret ? save_with_secret(app_id, secret) : save_app(app_id, name: identity.app_name(app_id))
  end

  private

  def save_with_secret(app_id, secret)
    result = identity.secret_check(app_id, secret)
    return render_error('meta_unavailable', :service_unavailable) if result[:matches].nil?
    return render_mismatch(app_id, secret) unless result[:matches]

    save_app(app_id, name: result[:name] || identity.app_name(app_id), secret: secret, secret_matches: true)
  end

  def save_app(app_id, name:, secret: nil, secret_matches: nil)
    config = @channel.provider_config.to_h.merge('meta_app_id' => app_id, 'meta_app_name' => name)
    config['app_secret'] = secret if secret
    unless @channel.update(provider_config: config)
      return render_error('save_failed', :unprocessable_entity, message: @channel.errors.full_messages.first)
    end

    @identity = nil
    secret_matches = identity.secret_check(app_id, identity.app_secret)[:matches] if secret_matches.nil? && identity.app_secret
    render json: payload.merge(secret_matches: secret_matches)
  end

  def render_mismatch(app_id, secret)
    owner = begin
      identity.secret_owner(secret, identity.subscribed_apps, except: app_id)
    rescue StandardError
      nil
    end
    render json: { error: 'secret_mismatch', app: { id: app_id, name: identity.app_name(app_id) }, owner: owner },
           status: :unprocessable_entity
  end

  def payload
    app = identity.current
    token_app = identity.token_app unless identity.embedded? || app[:source] == 'token'
    token_app = nil if token_app.blank? || token_app[:id].blank? || token_app[:id] == app[:id]
    {
      app_id: app[:id], app_name: app[:name], source: app[:source], editable: !identity.embedded?,
      secret_configured: identity.app_secret.present?, token_app: token_app&.slice(:id, :name)
    }
  end

  def render_error(error, status, **details)
    render json: { error: error, **details.compact }, status: status
  end

  def identity
    @identity ||= Whatsapp::MetaAppIdentity.new(@channel)
  end

  def ensure_administrator
    return if Current.account_user&.administrator?

    render json: { error: 'Only administrators can change the Meta app of an inbox' }, status: :forbidden
  end

  def fetch_inbox
    @inbox = Current.account.inboxes.find(params[:inbox_id])
    @channel = @inbox.channel
    response.headers['Cache-Control'] = 'no-store'
    return if @channel.is_a?(Channel::Whatsapp) && @channel.provider == 'whatsapp_cloud'

    render json: { error: 'Meta app only available for WhatsApp Cloud API channels' }, status: :bad_request
  end
end
