# What every QR provider adapter answers. The rest of Whatsapp::Qr (session, webhooks, sending)
# only talks to this interface and to the normalized hashes below, never to a provider payload.
#
# Connection statuses use the WAHA words, so the inbox screens are the same for every provider:
# STARTING, SCAN_QR_CODE, WORKING, STOPPED, FAILED and MISSING (the instance is gone).
#
# Events (string keys, they travel through Sidekiq):
#   { 'type' => 'message', 'id', 'chat', 'from_me', 'push_name', 'text', 'reply_to',
#     'media' => { 'kind', 'mimetype', 'filename', 'ref' }, 'location' => { 'latitude', 'longitude', 'name' },
#     'vcards' => [] }
#   { 'type' => 'status', 'ids' => [], 'status' => 'sent' | 'delivered' | 'read' | 'failed', 'error' }
#   { 'type' => 'reaction', 'id', 'message_id', 'from_me', 'emoji' (nil: removed), 'reacted_at' => seconds }
#   { 'type' => 'connection', 'status', 'me_phone', 'me_name' }
# 'chat' is the contact: phone digits, or "<digits>@lid" while WhatsApp hides the phone.
class Whatsapp::Qr::BaseAdapter
  Error = Whatsapp::Qr::Client::Error
  MEDIA_KINDS = %w[image video audio document sticker].freeze

  attr_reader :channel, :settings

  def initialize(channel:, settings:)
    @channel = channel
    @settings = settings
  end

  def self.label
    raise NotImplementedError
  end

  # Checks the URL and key of the Super Admin page; returns a short text for the success message.
  def self.test_connection(_settings)
    raise NotImplementedError
  end

  def self.testable?
    true
  end

  def label
    self.class.label
  end

  # Inbox fields typed by the account admin (only Z-API: its instances are created on the Z-API site).
  def self.input_keys
    []
  end

  # Creates or checks the instance and points its webhook at Chatwoot. Returns the provider_config
  # values to keep ('instance_token' is stored encrypted by WhatsappQrSession).
  def setup!(webhook_url:, webhook_secret:, &store)
    raise NotImplementedError
  end

  # { 'status' => ..., 'me_phone' => digits or nil, 'me_name' => ... }
  def connection(need_me: false)
    raise NotImplementedError
  end

  # Data URI of the QR code while the instance waits for a scan.
  def qr_code
    raise NotImplementedError
  end

  def reconnect!
    raise NotImplementedError
  end

  def logout!
    raise NotImplementedError
  end

  def remove!
    raise NotImplementedError
  end

  # Returns the WhatsApp id of the sent message.
  def send_text(chat, text, reply_to: nil)
    raise NotImplementedError
  end

  # media: { kind: 'image' | 'video' | 'audio' | 'document', data: base64, mimetype:, filename:, caption: }
  def send_media(chat, media, reply_to: nil)
    raise NotImplementedError
  end

  # location and contact: a SharedAttachments::Outgoing.
  def send_location(chat, location)
    raise NotImplementedError
  end

  def send_contact(chat, contact)
    raise NotImplementedError
  end

  # emoji nil removes the reaction. Returns the id of the reaction, when the provider gives one.
  def send_reaction(chat, message_id, emoji)
    raise NotImplementedError
  end

  # How old a message can be to take a reaction.
  def reaction_max_age
    30.days
  end

  # Marks the contact's message as read (blue ticks on the contact's phone).
  def mark_read(chat, message_id)
    raise NotImplementedError
  end

  # Whether a webhook call (already matched by its URL token) really comes from this instance.
  def authentic_webhook?(_headers, _payload)
    raise NotImplementedError
  end

  # The payload without secrets, as it is queued for Webhooks::WhatsappQrEventsJob.
  def queued_payload(payload)
    payload
  end

  def events(_payload)
    raise NotImplementedError
  end

  # { io:, content_type:, filename: } of the media of an incoming message, or nil.
  def download(_ref, max_size:)
    raise NotImplementedError
  end

  private

  # The time of a provider, in seconds or milliseconds.
  def seconds(time)
    time = time.to_i
    time > 100_000_000_000 ? time / 1000 : time
  end

  def instance
    channel.provider_config['instance'].to_s
  end

  def instance_token
    channel.qr_instance_token
  end

  def jid_for(chat)
    value = chat.to_s.delete('+')
    value.match?(/\A\d+\z/) ? "#{value}@s.whatsapp.net" : value
  end

  def number_for(chat)
    chat.to_s.delete('+')
  end

  # Phone digits or "<digits>@lid" of a WhatsApp id; nil for groups, channels and broadcasts.
  def chat_from(id)
    value = id.to_s.strip
    return if value.blank? || Whatsapp::Waha::ChatId.ignored?(value) || value.end_with?('-group')
    return value if Whatsapp::Waha::ChatId.lid_source_id?(value)

    Whatsapp::Waha::ChatId.phone(value) || (value.split(':').first if value.match?(/\A\d{5,20}(:\d+)?\z/))
  end

  def phone_from(id)
    value = chat_from(id)
    value unless value.to_s.include?('@')
  end

  def data_uri(value, mimetype = 'image/png')
    value = value.to_s
    return if value.blank?
    return value if value.start_with?('data:')

    "data:#{mimetype};base64,#{value}"
  end

  def media_data_uri(media)
    "data:#{media[:mimetype]};base64,#{media[:data]}"
  end

  # Base64 in a reply, decoded only when it fits the size limit.
  def decoded_media(base64, max_size:)
    raise Error, 'Media too large' if base64.to_s.bytesize > (max_size * 4 / 3) + 4

    StringIO.new(Base64.decode64(base64.to_s))
  end

  # Public media links in a payload: https only, never with credentials, no redirects.
  def download_url(url, max_size:)
    uri = URI.parse(url.to_s)
    raise Error, 'Media URL is not https' unless uri.is_a?(URI::HTTPS) && uri.host.present? && uri.userinfo.blank?

    Down.download(uri.to_s, max_size: max_size, max_redirects: 0, open_timeout: Whatsapp::Qr::Client::OPEN_TIMEOUT,
                            read_timeout: Whatsapp::Qr::Client::SEND_TIMEOUT)
  rescue URI::InvalidURIError
    raise Error, 'Invalid media URL'
  end

  def secure_equal?(first, second)
    first.present? && second.present? && ActiveSupport::SecurityUtils.secure_compare(first.to_s, second.to_s)
  end

  def media_kind(type)
    value = type.to_s.downcase.delete_suffix('message')
    value = 'document' if value.start_with?('document')
    value = 'audio' if value == 'ptt'
    MEDIA_KINDS.include?(value) ? value : nil
  end

  def vcard_list(*cards)
    cards.flatten.select { |card| card.is_a?(String) && card.include?('BEGIN:VCARD') }
  end
end
