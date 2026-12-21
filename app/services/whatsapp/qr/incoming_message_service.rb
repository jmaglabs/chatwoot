# Creates Chatwoot messages from the normalized message events of a QR provider: messages from
# contacts, and messages typed on the linked phone, which show up as outgoing with the external_echo
# flag (they already left the phone, so they are never sent again).
class Whatsapp::Qr::IncomingMessageService
  MAX_MEDIA_SIZE = 100.megabytes

  attr_reader :channel, :event

  def initialize(channel:, event:)
    @channel = channel
    @event = event
    @inbox = channel.inbox
  end

  def perform
    return unless processable?
    return if @inbox.messages.exists?(source_id: message_id)
    return unless Whatsapp::MessageDedupLock.new("whatsapp_qr:#{channel.id}:#{message_id}").acquire!

    @contact_inbox = Whatsapp::Qr::ContactResolver.new(channel: channel, chat: event['chat'], push_name: event['push_name']).perform
    @contact = @contact_inbox.contact
    @conversation = find_conversation || create_conversation
    create_message
  end

  private

  def from_me?
    event['from_me'] == true
  end

  def message_id
    event['id'].to_s
  end

  def media
    event['media'].is_a?(Hash) ? event['media'] : nil
  end

  def vcards
    Array(event['vcards']).first(10)
  end

  def processable?
    return false if message_id.blank? || event['chat'].blank?

    event['text'].present? || media.present? || event['location'].is_a?(Hash) || vcards.any?
  end

  def find_conversation
    conversations = @contact_inbox.conversations
    conversations = conversations.where.not(status: :resolved) unless @inbox.lock_to_single_conversation
    conversations.last
  end

  def create_conversation
    ::Conversation.create!(account_id: @inbox.account_id, inbox_id: @inbox.id, contact_id: @contact.id, contact_inbox_id: @contact_inbox.id)
  end

  def create_message
    @message = @conversation.messages.build(
      content: event['text'].presence,
      account_id: @inbox.account_id,
      inbox_id: @inbox.id,
      message_type: from_me? ? :outgoing : :incoming,
      # Delivered keeps SendReplyJob from sending a message that already left the phone.
      status: from_me? ? :delivered : :sent,
      sender: from_me? ? nil : @contact,
      source_id: message_id,
      content_attributes: content_attributes
    )
    attach_location
    attach_contacts
    attach_media if media
    @message.content ||= I18n.t('conversations.messages.whatsapp.waha_media_unavailable') if @message.attachments.empty?
    @message.save!
  end

  def content_attributes
    attributes = from_me? ? { external_echo: true } : {}
    reply = event['reply_to'].present? ? @conversation.messages.where(source_id: event['reply_to'].to_s).last : nil
    if reply
      attributes[:in_reply_to] = reply.id
      attributes[:in_reply_to_external_id] = reply.source_id
    end
    attributes
  end

  def attach_media
    file = Whatsapp::Providers::QrService.download(channel, media['ref'], max_size: MAX_MEDIA_SIZE)
    return log_media_problem('no media') if file.blank?

    content_type = media['mimetype'].presence || file[:content_type].presence || 'application/octet-stream'
    @message.attachments.new(
      account_id: @message.account_id,
      file_type: attachment_type(content_type, media['kind']),
      file: { io: file[:io], filename: filename(file, content_type), content_type: content_type }
    )
  rescue Whatsapp::Qr::Client::Error, Down::Error => e
    log_media_problem(e.message)
  end

  def filename(file, content_type)
    name = media['filename'].presence || file[:filename].presence
    return name.to_s.first(255) if name.present?

    extension = Rack::Mime::MIME_TYPES.invert[content_type.split(';').first.to_s.strip]
    "#{media['kind'] || 'file'}-#{message_id.last(12)}#{extension}"
  end

  def attach_location
    location = event['location']
    return unless location.is_a?(Hash) && location['latitude'].present?

    @message.attachments.new(
      account_id: @message.account_id, file_type: :location,
      coordinates_lat: location['latitude'], coordinates_long: location['longitude'],
      fallback_title: location['name'].to_s.first(255)
    )
  end

  def attach_contacts
    vcards.each do |card|
      name = card[/^FN[^:\n]*:(.+)$/, 1].to_s.strip
      phone = card[/waid=(\d+)/, 1].presence || card[/^TEL[^:\n]*:(.+)$/, 1].to_s.gsub(/[^\d+]/, '')
      @message.content ||= name.presence
      @message.attachments.new(
        account_id: @message.account_id, file_type: :contact,
        fallback_title: phone.to_s.first(255), meta: { first_name: name.first(255), last_name: '' }
      )
    end
  end

  def attachment_type(content_type, kind)
    case content_type.to_s
    when %r{\Aimage/} then :image
    when %r{\Aaudio/} then :audio
    when %r{\Avideo/} then :video
    else kind == 'sticker' ? :image : :file
    end
  end

  def log_media_problem(reason)
    Rails.logger.warn "[WHATSAPP_QR] Media of message #{message_id} on channel #{channel.id} not downloaded: #{reason.to_s.truncate(200)}"
  end
end
