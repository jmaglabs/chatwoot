# The instance behind a WhatsApp inbox linked by QR code (Evolution API, Uazapi or Z-API): setup with
# our webhook, QR code, connection state, reconnect, logout and removal. The payload of #state is the
# one of Whatsapp::Waha::SessionService, so the inbox screens are shared.
class Whatsapp::Qr::SessionService
  CONNECTED = 'WORKING'.freeze
  DISCONNECTED_STATUSES = %w[STOPPED FAILED].freeze
  STATUSES = %w[STARTING SCAN_QR_CODE WORKING STOPPED FAILED MISSING].freeze

  attr_reader :channel

  def initialize(channel, adapter: nil)
    @channel = channel
    @adapter = adapter
  end

  def ensure!
    attributes = adapter.setup!(webhook_url: webhook_url, webhook_secret: channel.provider_config['webhook_secret']) do |created|
      channel.write_qr_state!(created)
    end
    channel.write_qr_state!(attributes.merge('last_error' => nil)) if attributes.present?
    refresh
  rescue Whatsapp::Qr::Client::Error => e
    record_error(e)
    raise
  end

  def state
    state_payload(refresh)
  rescue Whatsapp::Qr::Client::Error => e
    record_error(e)
    raise
  end

  # New QR code: asks the provider to connect again, or sets the instance up again when it is gone.
  def reconnect!
    current = refresh
    case current['status']
    when CONNECTED then nil
    when 'MISSING' then ensure!
    else adapter.reconnect!
    end
    state
  rescue Whatsapp::Qr::Client::Error => e
    record_error(e)
    raise
  end

  def disconnect!
    adapter.logout!
    state
  end

  def destroy!
    adapter.remove!
  end

  # Stores a status coming from the provider (webhook or API) and flags the inbox for reconnection.
  def apply_status!(status, me_phone: nil, me_name: nil)
    return unless STATUSES.include?(status)

    attributes = { 'status' => status, 'last_error' => nil }
    attributes.merge!(me_attributes(me_phone, me_name)) if status == CONNECTED && me_phone.present?
    channel.write_qr_state!(attributes)
    update_reauthorization(status)
  end

  def webhook_url
    "#{ENV.fetch('FRONTEND_URL', '').delete_suffix('/')}/webhooks/whatsapp_qr/#{channel.provider}/#{channel.provider_config['webhook_token']}"
  end

  private

  def adapter
    @adapter ||= Whatsapp::Qr::Providers.adapter_for(channel)
  end

  def refresh
    current = adapter.connection(need_me: channel.provider_config['me_id'].blank?)
    apply_status!(current['status'], me_phone: current['me_phone'], me_name: current['me_name'])
    current
  end

  def update_reauthorization(status)
    if status == CONNECTED
      channel.reauthorized! if channel.reauthorization_required?
    elsif DISCONNECTED_STATUSES.include?(status)
      channel.prompt_reauthorization! unless channel.reauthorization_required?
    end
  end

  def record_error(error)
    channel.write_qr_state!('last_error' => error.message.truncate(200))
  end

  def state_payload(current)
    status = current['status']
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
    adapter.qr_code
  rescue Whatsapp::Qr::Client::Error => e
    Rails.logger.warn "[WHATSAPP_QR] QR code unavailable for channel #{channel.id}: #{e.message}"
    nil
  end

  def me_attributes(phone, name)
    {
      'me_id' => "+#{phone}",
      'me_name' => name.presence,
      'phone_mismatch' => !Whatsapp::Waha::ChatId.same_phone?(phone, channel.phone_number)
    }
  end
end
