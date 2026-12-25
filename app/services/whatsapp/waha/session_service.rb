# Manages the WAHA session behind a WhatsApp inbox: creation with our webhook, QR code,
# connection status, reconnect, logout and removal.
class Whatsapp::Waha::SessionService
  # message.any carries incoming messages and the ones typed on the phone, so "message" is not needed.
  # group.v2.join and group.v2.update carry the name of a WhatsApp group.
  WEBHOOK_EVENTS = %w[message.any message.reaction message.ack message.edited message.revoked session.status
                      group.v2.join group.v2.update].freeze
  # Groups come in (each one becomes a group conversation); channels, status and broadcast lists do not.
  IGNORED_CHATS = { status: true, groups: false, channels: true, broadcast: true }.freeze
  # Updating a session restarts it in WAHA: no new try for a while, and no disconnection email.
  WEBHOOK_SYNC_INTERVAL = 10.minutes
  WEBHOOK_SYNC_GRACE = 2.minutes
  CONNECTED = 'WORKING'.freeze
  DISCONNECTED_STATUSES = %w[STOPPED FAILED].freeze
  STATUSES = %w[STOPPED STARTING SCAN_QR_CODE PASSKEY_REQUIRED PASSKEY_CONFIRMATION_REQUIRED WORKING FAILED].freeze

  attr_reader :channel

  def initialize(channel, client: nil)
    @channel = channel
    @client = client
  end

  # Creates the session (or refreshes its webhook when it already exists) and starts it.
  def ensure!
    info = begin
      client.session(session_name)
    rescue Whatsapp::Waha::Client::Error => e
      raise unless e.not_found?

      nil
    end

    info = info ? update_and_start(info) : client.create_session(session_name, session_config)
    record_session(info)
  rescue Whatsapp::Waha::Client::Error => e
    record_error(e)
    raise
  end

  # Current state for the inbox screens. Adds the QR code while WAHA waits for a scan.
  def state
    info = client.session(session_name)
    record_session(info)
    schedule_webhook_sync(info)
    state_payload(info)
  rescue Whatsapp::Waha::Client::Error => e
    return state_payload({ 'status' => 'MISSING' }) if e.not_found?

    record_error(e)
    raise
  end

  # New QR code or a fresh start, depending on where the session is.
  def reconnect!
    info = client.session(session_name)
    case info['status']
    when CONNECTED then info
    when 'STOPPED' then client.start_session(session_name)
    else client.restart_session(session_name)
    end
    state
  rescue Whatsapp::Waha::Client::Error => e
    raise unless e.not_found?

    ensure!
    state
  end

  # Unlinks the phone. The session stays so a new QR code can be generated later.
  def disconnect!
    client.logout_session(session_name)
    state
  end

  def destroy!
    client.delete_session(session_name)
  rescue Whatsapp::Waha::Client::Error => e
    raise unless e.not_found?
  end

  # Stores a status coming from WAHA (webhook or API) and flags the inbox for reconnection.
  def apply_status!(status, me_info = nil)
    return unless STATUSES.include?(status)

    attributes = { 'status' => status, 'last_error' => nil }
    attributes.merge!(me_attributes(me_info)) if status == CONNECTED && me_info.present?
    channel.write_waha_state!(attributes)

    update_reauthorization(status)
  end

  # Rewrites the webhook of a session created with older events or another Chatwoot URL.
  def sync_webhook!
    info = client.session(session_name)
    return unless info['status'] == CONNECTED && webhook_outdated?(info)

    channel.write_waha_state!('webhook_synced_at' => Time.current.to_i)
    client.update_session(session_name, session_config)
  end

  def webhook_outdated?(info)
    config = info['config']
    return false unless config.is_a?(Hash) && ENV.fetch('FRONTEND_URL', '').present?

    ours = Array(config['webhooks']).find { |hook| hook.is_a?(Hash) && hook['url'] == webhook_url }
    ours.nil? || (WEBHOOK_EVENTS - Array(ours['events'])).any? || ignores_groups?(config)
  end

  def webhook_url
    "#{ENV.fetch('FRONTEND_URL', '').delete_suffix('/')}/webhooks/waha/#{channel.provider_config['webhook_token']}"
  end

  private

  # Sessions created before groups came in still have "ignore groups" on.
  def ignores_groups?(config)
    ignore = config['ignore']
    ignore.is_a?(Hash) && ignore['groups'] == true
  end

  def client
    @client ||= Whatsapp::Waha::Client.new
  end

  def session_name
    channel.provider_config['session']
  end

  def update_and_start(info)
    client.update_session(session_name, session_config)
    return info unless %w[STOPPED FAILED].include?(info['status'])

    client.start_session(session_name)
  end

  def session_config
    {
      metadata: { 'chatwoot.channel_id' => channel.id.to_s, 'chatwoot.account_id' => channel.account_id.to_s },
      ignore: IGNORED_CHATS,
      webhooks: [
        {
          url: webhook_url,
          events: WEBHOOK_EVENTS,
          hmac: { key: channel.provider_config['hmac_key'] },
          retries: { policy: 'exponential', attempts: 6, delaySeconds: 2 }
        }
      ]
    }
  end

  def record_session(info)
    return info unless info.is_a?(Hash)

    apply_status!(info['status'], info['me'])
    info
  end

  # Acts only when the state flips: the QR screen polls every few seconds and WAHA repeats
  # session.status, while prompt_reauthorization! emails the admins on every call.
  def update_reauthorization(status)
    if status == CONNECTED
      channel.reauthorized! if channel.reauthorization_required?
    elsif DISCONNECTED_STATUSES.include?(status)
      channel.prompt_reauthorization! unless channel.reauthorization_required? || webhook_sync_recent?(WEBHOOK_SYNC_GRACE)
    end
  end

  def webhook_sync_recent?(window)
    channel.provider_config['webhook_synced_at'].to_i > window.ago.to_i
  end

  def schedule_webhook_sync(info)
    return unless info.is_a?(Hash) && info['status'] == CONNECTED && webhook_outdated?(info)
    return if webhook_sync_recent?(WEBHOOK_SYNC_INTERVAL)

    channel.write_waha_state!('webhook_synced_at' => Time.current.to_i)
    Whatsapp::Waha::WebhookSyncJob.perform_later(channel.id)
  end

  def record_error(error)
    channel.write_waha_state!('last_error' => error.message.truncate(200))
  end

  def state_payload(info)
    status = info['status']
    {
      status: status,
      connected: status == CONNECTED,
      me_name: channel.provider_config['me_name'],
      me_phone: channel.provider_config['me_id'],
      phone_mismatch: channel.provider_config['phone_mismatch'] == true,
      qr_code: (qr_code if status == 'SCAN_QR_CODE'),
      last_error: channel.provider_config['last_error']
    }
  end

  def qr_code
    image = client.qr_image(session_name)
    return unless image.is_a?(Hash) && image['data'].present?

    "data:#{image['mimetype'].presence || 'image/png'};base64,#{image['data']}"
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.warn "[WAHA] QR code unavailable for channel #{channel.id}: #{e.message}"
    nil
  end

  def me_attributes(me_info)
    phone = Whatsapp::Waha::ChatId.phone_from_me(me_info)
    {
      'me_id' => phone ? "+#{phone}" : nil,
      'me_name' => me_info['pushName'].presence,
      'phone_mismatch' => phone.present? && !Whatsapp::Waha::ChatId.same_phone?(phone, channel.phone_number)
    }
  end
end
