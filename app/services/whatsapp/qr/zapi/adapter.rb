# Z-API (https://developer.z-api.io). Instances are bought and created on the Z-API site, so the
# account admin types the instance ID and token when creating the inbox (the token is stored
# encrypted); the Super Admin keeps the API URL and the account security token (Client-Token header).
# Z-API does not sign webhooks: they carry the instance ID, which is checked, and only https
# webhook URLs are accepted by Z-API.
class Whatsapp::Qr::Zapi::Adapter < Whatsapp::Qr::BaseAdapter
  include Whatsapp::Qr::Zapi::LocationAndContact
  include Whatsapp::Qr::Zapi::Reactions

  STATUSES = { 'SENT' => 'sent', 'RECEIVED' => 'delivered', 'READ' => 'read', 'PLAYED' => 'read' }.freeze
  MEDIA = {
    'image' => %w[imageUrl image], 'video' => %w[videoUrl video], 'audio' => %w[audioUrl audio],
    'document' => %w[documentUrl document], 'sticker' => %w[stickerUrl sticker]
  }.freeze
  INSTANCE_FORMAT = /\A[A-Za-z0-9_-]{8,64}\z/

  def self.label
    'Z-API'
  end

  # Z-API has no call that checks the Client-Token without an instance.
  def self.testable?
    false
  end

  def self.input_keys
    %w[instance_id instance_token]
  end

  def self.valid_instance_value?(value)
    INSTANCE_FORMAT.match?(value.to_s)
  end

  def setup!(webhook_url:, webhook_secret: nil) # rubocop:disable Lint/UnusedMethodArgument
    client.put('/update-every-webhooks', { value: webhook_url, notifySentByMe: true })
    {}
  end

  def connection(need_me: false)
    response = client.get('/status')
    response = {} unless response.is_a?(Hash)
    status = response['connected'] == true ? 'WORKING' : 'SCAN_QR_CODE'
    result = { 'status' => status }
    result.merge!(device) if need_me && status == 'WORKING'
    result
  rescue Error => e
    return { 'status' => 'MISSING' } if e.not_found?

    raise
  end

  def qr_code
    response = client.get('/qr-code/image')
    data_uri(response['value']) if response.is_a?(Hash) && response['connected'] != true
  end

  # Restarting brings the QR codes back after they stopped changing.
  def reconnect!
    client.get('/restart')
  end

  def logout!
    client.get('/disconnect')
  end

  # The instance belongs to the customer's Z-API account and stays there.
  def remove!
    nil
  end

  def send_text(chat, text, reply_to: nil)
    body = { phone: number_for(chat), message: text }
    body[:messageId] = reply_to if reply_to.present?
    message_id(client.post('/send-text', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  def send_media(chat, media, reply_to: nil)
    path, body = media_request(chat, media)
    body[:messageId] = reply_to if reply_to.present?
    message_id(client.post(path, body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  def mark_read(chat, message_id)
    client.post('/read-message', { phone: number_for(chat), messageId: message_id })
  end

  def authentic_webhook?(_headers, payload)
    secure_equal?(payload['instanceId'], instance)
  end

  def events(payload)
    case payload['type'].to_s
    when 'ReceivedCallback' then [payload['reaction'].present? ? reaction_event(payload) : message_event(payload)].compact
    when 'MessageStatusCallback' then [status_event(payload)].compact
    when 'DeliveryCallback' then [delivery_event(payload)].compact
    when 'ConnectedCallback' then [{ 'type' => 'connection', 'status' => 'WORKING', 'me_phone' => phone_from(payload['phone']) }.compact]
    when 'DisconnectedCallback' then [{ 'type' => 'connection', 'status' => 'STOPPED' }]
    else []
    end
  end

  def download(ref, max_size:)
    file = download_url(ref['url'], max_size: max_size)
    { io: file, content_type: file.content_type, filename: file.original_filename }
  end

  private

  def client
    @client ||= begin
      raise Whatsapp::Qr::Client::NotConfiguredError, 'Z-API instance is missing' if instance.blank? || instance_token.blank?

      Whatsapp::Qr::Client.new(base_url: "#{settings.api_url}/instances/#{escape(instance)}/token/#{escape(instance_token)}",
                               headers: { 'Client-Token' => settings.api_key }, label: label)
    end
  end

  def escape(value)
    ERB::Util.url_encode(value.to_s)
  end

  def device
    response = client.get('/device')
    return {} unless response.is_a?(Hash)

    { 'me_phone' => phone_from(response['phone']), 'me_name' => response['name'].presence }
  rescue Error
    {}
  end

  def media_request(chat, media)
    phone = number_for(chat)
    case media[:kind]
    when 'audio' then ['/send-audio', { phone: phone, audio: media_data_uri(media), waveform: true }]
    when 'image' then ['/send-image', { phone: phone, image: media_data_uri(media), caption: media[:caption] }.compact]
    when 'video' then ['/send-video', { phone: phone, video: media_data_uri(media), caption: media[:caption] }.compact]
    else ["/send-document/#{extension(media)}", { phone: phone, document: media_data_uri(media), fileName: media[:filename],
                                                  caption: media[:caption] }.compact]
    end
  end

  def extension(media)
    ext = File.extname(media[:filename].to_s).delete('.').downcase
    ext = Rack::Mime::MIME_TYPES.invert[media[:mimetype].to_s].to_s.delete('.') if ext.blank?
    ext.match?(/\A[a-z0-9]{1,10}\z/) ? ext : 'bin'
  end

  def message_id(response)
    return unless response.is_a?(Hash)

    response['messageId'].presence || response['id'].presence
  end

  def message_event(payload)
    return if skipped?(payload)

    chat = contact_chat(payload)
    return if chat.blank?

    kind, content = media_content(payload)
    {
      'type' => 'message', 'id' => payload['messageId'], 'chat' => chat, 'from_me' => payload['fromMe'] == true,
      'push_name' => (payload['senderName'].to_s.strip.presence unless payload['fromMe']),
      'text' => payload.dig('text', 'message').presence || content&.dig('caption').presence,
      'reply_to' => payload['referenceMessageId'].presence, 'media' => media_of(kind, content),
      'location' => location_of(payload['location']), 'vcards' => vcards_of(payload['contact'])
    }.compact
  end

  # Groups, channels, broadcasts and the echo of our own API sends.
  def skipped?(payload)
    payload['messageId'].blank? || payload['isGroup'] == true || payload['isNewsletter'] == true || payload['broadcast'] == true ||
      (payload['fromMe'] == true && payload['fromApi'] == true)
  end

  def contact_chat(payload)
    chat = chat_from(payload['phone'])
    return chat unless chat.nil? || chat.include?('@lid')

    chat || chat_from(payload['chatLid']) || chat_from(payload['senderLid'])
  end

  def media_content(payload)
    MEDIA.each do |kind, (_url_key, key)|
      return [kind, payload[key]] if payload[key].is_a?(Hash)
    end
    nil
  end

  def media_of(kind, content)
    return unless kind

    url = content[MEDIA[kind].first]
    { 'kind' => kind, 'mimetype' => content['mimeType'], 'filename' => content['fileName'], 'ref' => { 'url' => url } } if url.present?
  end

  def location_of(location)
    return unless location.is_a?(Hash) && location['latitude'].present?

    { 'latitude' => location['latitude'], 'longitude' => location['longitude'], 'name' => location['name'] || location['address'] }
  end

  def vcards_of(contact)
    vcard_list(contact['vCard']) if contact.is_a?(Hash)
  end

  def status_event(payload)
    status = STATUSES[payload['status'].to_s]
    ids = Array(payload['ids']).compact_blank
    { 'type' => 'status', 'ids' => ids, 'status' => status } if status && ids.any?
  end

  def delivery_event(payload)
    return if payload['error'].blank? || payload['messageId'].blank?

    { 'type' => 'status', 'ids' => [payload['messageId']], 'status' => 'failed', 'error' => payload['error'].to_s.truncate(200) }
  end
end
