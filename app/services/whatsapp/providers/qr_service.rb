# Sends messages of WhatsApp inboxes linked by QR code through Evolution API, Uazapi or Z-API
# (Whatsapp::Qr). The provider URL and key are installation settings (Super Admin > Settings > WhatsApp).
class Whatsapp::Providers::QrService < Whatsapp::Providers::BaseService
  ATTACHMENT_KINDS = { 'image' => 'image', 'audio' => 'audio', 'video' => 'video' }.freeze

  def self.download(channel, ref, max_size:)
    return if ref.blank?

    Whatsapp::Qr::Providers.adapter_for(channel).download(ref, max_size: max_size)
  end

  def send_message(source_id, message)
    @message = message
    shared = SharedAttachments::Outgoing.for(message)
    message_id = if shared
                   shared.location? ? adapter.send_location(source_id, shared) : adapter.send_contact(source_id, shared)
                 elsif message.attachments.present?
                   send_attachments(source_id, message)
                 else
                   adapter.send_text(source_id, text_content(message), reply_to: reply_to_id(message))
                 end
    mark_contact_messages_read(source_id, message) if message_id.present?
    message_id
  rescue Whatsapp::Qr::Client::Error => e
    Rails.logger.error "[WHATSAPP_QR] #{whatsapp_channel.provider} send failed for channel #{whatsapp_channel.id}: #{e.message}"
    mark_failed(message, e.message)
    nil
  end

  def supports_reactions?
    true
  end

  def reaction_max_age
    adapter.reaction_max_age
  end

  # emoji nil removes the reaction. Returns the id of the reaction, when the provider gives one.
  def send_reaction(source_id, message_id, emoji)
    adapter.send_reaction(source_id, message_id, emoji)
  rescue Whatsapp::Qr::Client::Error => e
    Rails.logger.warn("[WHATSAPP_QR] #{whatsapp_channel.provider} reaction not sent for channel #{whatsapp_channel.id}: #{e.message}")
    raise MessageReactions::Refused, I18n.t('message_reactions.errors.phone_disconnected')
  end

  # WhatsApp Web accounts have no Meta templates.
  def send_template(_chat_id, _template_info, message)
    mark_failed(message, I18n.t('errors.whatsapp.qr.templates_unsupported'))
    nil
  end

  def sync_templates
    whatsapp_channel.mark_message_templates_updated
  end

  def validate_provider_config?
    Whatsapp::Qr::Providers.available?(whatsapp_channel.provider)
  end

  def media_url(_media_id)
    nil
  end

  def api_headers
    {}
  end

  private

  def adapter
    @adapter ||= Whatsapp::Qr::Providers.adapter_for(whatsapp_channel)
  end

  # Chatwoot sends one attachment per message for WhatsApp; the caption goes with the first file.
  def send_attachments(source_id, message)
    ids = message.attachments.each_with_index.map do |attachment, index|
      caption = index.zero? ? message.outgoing_content.presence : nil
      adapter.send_media(source_id, media_payload(attachment, caption), reply_to: (reply_to_id(message) if index.zero?))
    end
    ids.compact.first
  end

  def media_payload(attachment, caption)
    blob = attachment.file.blob
    kind = ATTACHMENT_KINDS.fetch(attachment.file_type.to_s, 'document')
    {
      kind: kind,
      data: blob.open { |file| Base64.strict_encode64(file.read) },
      mimetype: blob.content_type.presence || 'application/octet-stream',
      filename: blob.filename.to_s,
      caption: (caption unless kind == 'audio')
    }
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

  # Read receipt for the contact: their last message shows as read once an agent answers.
  def mark_contact_messages_read(source_id, message)
    last_incoming = message.conversation.messages.incoming.where.not(source_id: nil).reorder(created_at: :desc).first
    return if last_incoming.blank?

    adapter.mark_read(source_id, last_incoming.source_id)
  rescue Whatsapp::Qr::Client::Error => e
    Rails.logger.info "[WHATSAPP_QR] Read receipt not sent for channel #{whatsapp_channel.id}: #{e.message}"
  end

  def mark_failed(message, error)
    return if message.blank?

    message.update!(status: :failed, external_error: error.to_s.truncate(255))
  end
end
