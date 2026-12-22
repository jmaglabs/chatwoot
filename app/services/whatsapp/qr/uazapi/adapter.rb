# Uazapi (uazapiGO v2, https://docs.uazapi.com). The Super Admin keeps the server URL and its admin
# token, used only to create instances; each inbox gets its own instance and keeps that instance
# token encrypted. Uazapi does not sign webhooks: they carry the instance token, which is checked.
class Whatsapp::Qr::Uazapi::Adapter < Whatsapp::Qr::BaseAdapter
  include Whatsapp::Qr::Uazapi::LocationAndContact
  include Whatsapp::Qr::Uazapi::Reactions

  STATES = { 'connected' => 'WORKING', 'connecting' => 'SCAN_QR_CODE', 'disconnected' => 'STOPPED', 'hibernated' => 'STOPPED' }.freeze
  RECEIPTS = { 'delivered' => 'delivered', 'read' => 'read', 'played' => 'read', 'sent' => 'sent', 'failed' => 'failed' }.freeze
  SKIPPED_TYPES = %w[reactionmessage protocolmessage editedmessage pollupdatemessage].freeze

  def self.label
    'Uazapi'
  end

  def self.test_connection(settings)
    instances = admin_client(settings).get('/instance/all')
    I18n.t('super_admin.whatsapp_qr.test.instances', count: Array(instances).size)
  end

  def self.admin_client(settings)
    Whatsapp::Qr::Client.new(base_url: settings.api_url, headers: { 'admintoken' => settings.api_key }, label: label)
  end

  # The token is stored as soon as the instance exists, so a failure further on never leaves a
  # second instance behind on the next try.
  def setup!(webhook_url:, webhook_secret: nil, &store) # rubocop:disable Lint/UnusedMethodArgument
    token = instance_token.presence || create_instance.tap { |created| store&.call('instance_token' => created) }
    @client = instance_client(token)
    @client.post('/webhook', { enabled: true, url: webhook_url, events: %w[messages messages_update connection],
                               excludeMessages: %w[wasSentByApi] })
    start_connection
    {}
  end

  def connection(need_me: false)
    response = status_response
    info = response['instance'].is_a?(Hash) ? response['instance'] : {}
    status = connection_status(response, info)
    return { 'status' => status } unless need_me && status == 'WORKING'

    { 'status' => status, 'me_phone' => owner_phone(response, info), 'me_name' => info['profileName'].presence }
  rescue Error => e
    # An instance removed on the Uazapi server answers 401 to its old token.
    return { 'status' => 'MISSING' } if e.not_found? || e.status == 401

    raise
  end

  def qr_code
    data_uri(status_response.dig('instance', 'qrcode'))
  end

  def reconnect!
    @status_response = nil
    start_connection
  end

  def logout!
    client.post('/instance/disconnect')
  end

  def remove!
    client.delete('/instance')
  rescue Error => e
    raise unless e.not_found? || e.status == 401
  end

  def send_text(chat, text, reply_to: nil)
    body = { number: number_for(chat), text: text }
    body[:replyid] = reply_to if reply_to.present?
    message_id(client.post('/send/text', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  def send_media(chat, media, reply_to: nil)
    body = { number: number_for(chat), type: media_type(media[:kind]), file: media[:data], mimetype: media[:mimetype] }
    body[:docName] = media[:filename] if media[:kind] == 'document'
    body[:text] = media[:caption] if media[:caption].present?
    body[:replyid] = reply_to if reply_to.present?
    message_id(client.post('/send/media', body, timeout: Whatsapp::Qr::Client::SEND_TIMEOUT))
  end

  def mark_read(chat, message_id)
    client.post('/message/markread', { id: [message_id] })
  rescue Error
    client.post('/chat/read', { number: number_for(chat), read: true })
  end

  def authentic_webhook?(_headers, payload)
    secure_equal?(payload['token'], instance_token)
  end

  def queued_payload(payload)
    payload.slice('EventType', 'message', 'event', 'type', 'instance', 'chat')
  end

  def events(payload)
    case payload['EventType'].to_s
    when 'messages' then [reaction_event(payload['message']) || message_event(payload['message'])].compact
    when 'messages_update' then [receipt_event(payload)].compact
    when 'connection' then [connection_event(payload['instance'])].compact
    else []
    end
  end

  def download(ref, max_size:)
    response = client.post('/message/download', { id: ref['id'], return_link: true, generate_mp3: false },
                           timeout: Whatsapp::Qr::Client::SEND_TIMEOUT)
    raise Error, 'Uazapi returned no media link' unless response.is_a?(Hash) && response['fileURL'].present?

    file = download_url(response['fileURL'], max_size: max_size)
    { io: file, content_type: response['mimetype'].presence || file.content_type, filename: file.original_filename }
  end

  private

  def client
    @client ||= instance_client(instance_token)
  end

  def instance_client(token)
    Whatsapp::Qr::Client.new(base_url: settings.api_url, headers: { 'token' => token }, label: label)
  end

  def create_instance
    response = self.class.admin_client(settings).post('/instance/create', { name: instance, systemName: 'chatwoot' })
    token = response['token'].presence || response.dig('instance', 'token') if response.is_a?(Hash)
    raise Error, 'Uazapi returned no instance token' if token.blank?

    token
  end

  # A connection already in progress answers 409: its QR code is still the one to scan.
  def start_connection
    client.post('/instance/connect', {})
  rescue Error => e
    raise unless e.conflict?
  end

  def status_response
    @status_response ||= client.get('/instance/status').then { |response| response.is_a?(Hash) ? response : {} }
  end

  def connection_status(response, info)
    STATES.fetch(info['status'].to_s, response.dig('status', 'connected') == true ? 'WORKING' : 'STOPPED')
  end

  def owner_phone(response, info)
    jid = response.dig('status', 'jid')
    jid = jid['user'] if jid.is_a?(Hash)
    phone_from(jid) || phone_from(info['owner'])
  end

  def media_type(kind)
    { 'audio' => 'ptt', 'document' => 'document', 'video' => 'video' }.fetch(kind, 'image')
  end

  def message_id(response)
    return unless response.is_a?(Hash)

    response['messageid'].presence || response['id'].to_s.split(':').last.presence
  end

  def message_event(message)
    return if skipped_message?(message)

    chat = contact_chat(message)
    return if chat.blank?

    content = message['content'].is_a?(Hash) ? message['content'] : {}
    {
      'type' => 'message', 'id' => message['messageid'], 'chat' => chat, 'from_me' => message['fromMe'] == true,
      'push_name' => (message['senderName'].to_s.strip.presence unless message['fromMe']),
      'text' => message['text'].presence || content['caption'].presence, 'reply_to' => message['quoted'].presence
    }.merge(attachments_of(message, content)).compact
  end

  # Groups, the echo of our own API sends, reactions, edits and protocol messages.
  def skipped_message?(message)
    return true unless message.is_a?(Hash)

    message['isGroup'] == true || message['wasSentByApi'] == true || message['messageid'].blank? ||
      SKIPPED_TYPES.include?(message['messageType'].to_s.downcase)
  end

  def attachments_of(message, content)
    type = message['messageType'].to_s
    { 'media' => media_of(message, type, content), 'location' => location_of(type, content), 'vcards' => vcards_of(type, content) }
  end

  # The chat may be a lid; the phone of the sender then comes apart in sender_pn.
  def contact_chat(message)
    chat = chat_from(message['chatid'])
    return chat unless chat.to_s.include?('@lid')

    (phone_from(message['sender_pn']) unless message['fromMe']) || phone_from(message['chat_pn']) || chat
  end

  def media_of(message, type, content)
    kind = media_kind(message['mediaType'].presence || type)
    return unless kind

    { 'kind' => kind, 'mimetype' => content['mimetype'], 'filename' => content['fileName'], 'ref' => { 'id' => message['messageid'] } }
  end

  def location_of(type, content)
    return unless type.downcase.include?('location')

    { 'latitude' => content['degreesLatitude'], 'longitude' => content['degreesLongitude'], 'name' => content['name'] || content['address'] }
  end

  def vcards_of(type, content)
    return unless type.downcase.start_with?('contact')

    vcard_list(content['vcard'], Array(content['contacts']).map { |contact| contact['vcard'] if contact.is_a?(Hash) })
  end

  # Receipts of our messages; ReadSelf and receipts from our own devices are not the contact's.
  def receipt_event(payload)
    event = payload['event'].is_a?(Hash) ? payload['event'] : {}
    return if event['IsFromMe'] == true

    status = RECEIPTS[event['Type'].to_s.downcase]
    ids = Array(event['MessageIDs']).compact_blank
    { 'type' => 'status', 'ids' => ids, 'status' => status } if status && ids.any?
  end

  def connection_event(info)
    return unless info.is_a?(Hash)

    status = STATES[info['status'].to_s]
    { 'type' => 'connection', 'status' => status, 'me_phone' => phone_from(info['owner']), 'me_name' => info['profileName'].presence } if status
  end
end
