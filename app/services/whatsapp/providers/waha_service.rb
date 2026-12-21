# Sends messages through a WAHA (WhatsApp HTTP API) session. The server URL and the API key are
# installation settings (Super Admin > Settings > WhatsApp > WAHA); the inbox only keeps the
# session name generated for it.
class Whatsapp::Providers::WahaService < Whatsapp::Providers::BaseService
  ATTACHMENT_KINDS = { 'image' => :image, 'audio' => :voice, 'video' => :video }.freeze
  CONVERTED_KINDS = %i[voice video].freeze

  def send_message(source_id, message)
    @message = message
    chat_id = Whatsapp::Waha::ChatId.for_source_id(source_id)
    shared = SharedAttachments::Outgoing.for(message)
    if shared
      send_shared(chat_id, message, shared)
    elsif message.attachments.present?
      send_attachments(chat_id, message)
    else
      deliver(:text, base_payload(chat_id, message).merge(text: text_content(message)))
    end
  end

  def supports_reactions?
    true
  end

  # emoji nil removes the reaction. Returns the short id: its echo may write the rest in another way.
  def send_reaction(source_id, reacted_message_id, emoji)
    response = client.react(session_name, reacted_message_id, emoji.to_s)
    Whatsapp::Waha::ChatId.short_id(message_id(response, Whatsapp::Waha::ChatId.for_source_id(source_id)))
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.warn("[WAHA] Reaction not sent for channel #{whatsapp_channel.id}: #{e.message}")
    raise MessageReactions::Refused, I18n.t('message_reactions.errors.phone_disconnected')
  end

  # WhatsApp Web sessions have no Meta templates.
  def send_template(_chat_id, _template_info, message)
    mark_failed(message, I18n.t('errors.whatsapp.waha.templates_unsupported'))
    nil
  end

  def sync_templates
    whatsapp_channel.mark_message_templates_updated
  end

  def validate_provider_config?
    Whatsapp::Waha::Config.available?
  end

  def media_url(_media_id)
    nil
  end

  def api_headers
    {}
  end

  def send_typing_indicator(source_id, _last_incoming_source_id)
    client.start_typing(session_name, Whatsapp::Waha::ChatId.for_source_id(source_id))
    true
  end

  def stop_typing_indicator(source_id)
    client.stop_typing(session_name, Whatsapp::Waha::ChatId.for_source_id(source_id))
    true
  end

  private

  # WAHA has a title, but no address, so both go in it.
  def send_shared(chat_id, message, shared)
    payload = base_payload(chat_id, message)
    if shared.location?
      title = [shared.name, shared.address].compact.join(', ').presence || shared.title
      deliver(:location, payload.merge(latitude: shared.latitude, longitude: shared.longitude, title: title))
    else
      deliver(:contact_vcard, payload.merge(contacts: [{ vcard: shared.vcard }]))
    end
  end

  # Chatwoot sends one attachment per message for WhatsApp; the caption goes with the first file.
  def send_attachments(chat_id, message)
    ids = message.attachments.each_with_index.map do |attachment, index|
      caption = index.zero? ? message.outgoing_content.presence : nil
      send_attachment(chat_id, message, attachment, caption)
    end
    ids.compact.first
  end

  def send_attachment(chat_id, message, attachment, caption)
    kind = ATTACHMENT_KINDS.fetch(attachment.file_type.to_s, :file)
    payload = base_payload(chat_id, message).merge(file: file_payload(attachment, kind))
    payload[:caption] = caption if caption.present? && kind != :voice
    payload[:convert] = true if CONVERTED_KINDS.include?(kind)
    deliver(kind, payload)
  end

  def file_payload(attachment, kind)
    blob = attachment.file.blob
    mimetype = blob.content_type.presence || 'application/octet-stream'
    mimetype = 'audio/ogg; codecs=opus' if kind == :voice && mimetype.start_with?('audio/ogg')
    data = blob.open { |file| Base64.strict_encode64(file.read) }
    { mimetype: mimetype, filename: blob.filename.to_s, data: data }
  end

  def base_payload(chat_id, message)
    payload = { session: session_name, chatId: chat_id }
    reply_to = reply_to_id(message)
    payload[:reply_to] = reply_to if reply_to.present?
    payload
  end

  def reply_to_id(message)
    reply_id = message.content_attributes['in_reply_to']
    return if reply_id.blank?

    message.conversation.messages.find_by(id: reply_id)&.source_id
  end

  # Interactive options are not reliable on WhatsApp Web, so they go as a numbered text list.
  def text_content(message)
    content = message.outgoing_content.to_s
    return content unless message.content_type == 'input_select'

    items = Array(message.content_attributes['items']).map { |item| item['title'] || item[:title] }.compact_blank
    ([content] + items.each_with_index.map { |title, index| "#{index + 1}. #{title}" }).compact_blank.join("\n")
  end

  def deliver(kind, payload)
    response = client.send_message(kind, payload)
    message_id(response, payload[:chatId])
  rescue Whatsapp::Waha::Client::Error => e
    Rails.logger.error "[WAHA] Send failed for channel #{whatsapp_channel.id}: #{e.message}"
    mark_failed(@message, e.message)
    nil
  end

  # WAHA answers with the WhatsApp message in the engine's own shape: an id string, an
  # { _serialized } object (WEBJS) or a { key: { id } } object (NOWEB/GOWS).
  def message_id(response, chat_id)
    return unless response.is_a?(Hash)

    serialized_id(response['id']) || key_id(response, chat_id)
  end

  def serialized_id(id)
    id = id['_serialized'] if id.is_a?(Hash)
    id.presence if id.is_a?(String)
  end

  def key_id(response, chat_id)
    short_id = response.dig('key', 'id') || response.dig('_data', 'key', 'id')
    "true_#{chat_id}_#{short_id}" if short_id.present?
  end

  def mark_failed(message, error)
    return if message.blank?

    message.update!(status: :failed, external_error: error.to_s.truncate(255))
  end

  def session_name
    whatsapp_channel.provider_config['session']
  end

  def client
    @client ||= Whatsapp::Waha::Client.new
  end
end
