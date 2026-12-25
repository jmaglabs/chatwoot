# Creates Chatwoot messages from WAHA "message"/"message.any" events: messages from contacts, and
# messages typed on the linked phone (fromMe with source "app"), which show up as outgoing with the
# external_echo flag: they already left the phone, so they are never sent again.
# A WhatsApp group is one conversation flagged group_chat; each message keeps who wrote it (group_sender).
class Whatsapp::Waha::IncomingMessageService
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
    return unless Whatsapp::MessageDedupLock.new("waha:#{channel.id}:#{message_id}").acquire!

    @contact_inbox = resolve_contact_inbox
    @contact = @contact_inbox.contact
    @conversation = find_conversation || create_conversation
    create_message
  end

  private

  def payload
    @payload ||= event['payload'].is_a?(Hash) ? event['payload'] : {}
  end

  def group?
    Whatsapp::Waha::ChatId.group?(chat_id)
  end

  def group_resolver
    @group_resolver ||= Whatsapp::Waha::GroupResolver.new(channel: channel, group_id: chat_id)
  end

  # The push name of a group message is the member's, never the group's.
  def resolve_contact_inbox
    return group_resolver.perform if group?

    Whatsapp::Waha::ContactResolver.new(channel: channel, chat_id: chat_id, push_name: push_name).perform
  end

  def from_me?
    payload['fromMe'] == true
  end

  def chat_id
    @chat_id ||= Whatsapp::Waha::IncomingEventService.chat_id_for(event).to_s
  end

  def message_id
    payload['id'].to_s
  end

  def processable?
    return false if message_id.blank? || skipped?

    payload['body'].present? || payload['hasMedia'] || payload['location'].is_a?(Hash) || vcards.any?
  end

  def skipped?
    ignored_chat? || protocol_message? || own_api_echo? || sent_by_chatwoot?
  end

  # Edits, deletions and reactions also travel as messages; edits and deletions come again as
  # message.edited and message.revoked (Whatsapp::Waha::MessageUpdateService).
  def protocol_message?
    raw = payload['_data'].is_a?(Hash) ? payload['_data'] : {}
    content = raw['Message'].is_a?(Hash) ? raw['Message'] : {}
    %w[protocolMessage editedMessage reactionMessage].any? { |key| content[key].present? } ||
      %w[protocol revoked reaction].include?(raw['type'].to_s)
  end

  # Channels, status updates and broadcasts are not conversations with a contact; groups are (group?).
  def ignored_chat?
    return false if group?

    Whatsapp::Waha::ChatId.ignored?(chat_id) || payload['participant'].present?
  end

  # Our own sends come back with source "api"; only messages typed on the phone are mirrored.
  def own_api_echo?
    from_me? && (event['event'] != 'message.any' || payload['source'] != 'app')
  end

  # A Chatwoot reply stores the WAHA id on send; the echo may come in another id format.
  def sent_by_chatwoot?
    return false unless from_me?

    recent = @inbox.messages.where(message_type: :outgoing, created_at: 1.day.ago..)
    Whatsapp::Waha::ChatId.last_by_short_id(recent, message_id).present?
  end

  # The push name of a fromMe message is ours, never the contact's.
  def push_name
    return if from_me?

    data = payload['_data'].is_a?(Hash) ? payload['_data'] : {}
    name = data['notifyName'].presence || data['pushName'].presence || data.dig('Info', 'PushName').presence
    name&.to_s&.strip.presence
  end

  def find_conversation
    conversations = @contact_inbox.conversations
    conversations = conversations.where.not(status: :resolved) unless @inbox.lock_to_single_conversation
    conversations.last
  end

  def create_conversation
    ::Conversation.create!(account_id: @inbox.account_id, inbox_id: @inbox.id, contact_id: @contact.id, contact_inbox_id: @contact_inbox.id,
                           group_chat: group?)
  end

  def create_message
    @message = @conversation.messages.build(
      content: payload['body'].presence,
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
    attach_media if payload['hasMedia']
    @message.content ||= I18n.t('conversations.messages.whatsapp.waha_media_unavailable') if @message.attachments.empty?
    @message.save!
  end

  def content_attributes
    attributes = from_me? ? { external_echo: true } : { referral: Whatsapp::Waha::AdReferral.from(payload) }.compact
    attributes[:group_sender] = group_resolver.sender(payload).presence if group? && !from_me?
    attributes.compact!
    reply = replied_message
    if reply
      attributes[:in_reply_to] = reply.id
      attributes[:in_reply_to_external_id] = reply.source_id
    end
    attributes
  end

  def replied_message
    reply_id = payload.dig('replyTo', 'id').to_s
    return if reply_id.blank?

    messages = @conversation.messages
    messages.where(source_id: reply_id).last || Whatsapp::Waha::ChatId.last_by_short_id(messages, reply_id)
  end

  def attach_media
    media = payload['media'].is_a?(Hash) ? payload['media'] : {}
    return log_media_problem(media['error'] || 'no media url') if media['url'].blank?

    file = Whatsapp::Waha::Client.new.download(media['url'], max_size: MAX_MEDIA_SIZE)
    content_type = media['mimetype'].presence || file.content_type
    @message.attachments.new(
      account_id: @message.account_id,
      file_type: attachment_type(content_type),
      file: { io: file, filename: media_filename(media, file), content_type: content_type }
    )
  rescue Whatsapp::Waha::Client::Error, Down::Error => e
    log_media_problem(e.message)
  end

  def media_filename(media, file)
    media['filename'].presence || file.original_filename.presence || message_id.last(20)
  end

  def attach_location
    location = payload['location']
    return unless location.is_a?(Hash) && location['latitude'].present?

    @message.attachments.new(
      account_id: @message.account_id,
      file_type: :location,
      coordinates_lat: location['latitude'],
      coordinates_long: location['longitude'],
      fallback_title: location['description'].to_s.first(255)
    )
  end

  def vcards
    @vcards ||= Array(payload['vCards']).select { |card| card.is_a?(String) && card.include?('BEGIN:VCARD') }
  end

  # Shared contacts: one contact attachment per card, with the name and the first phone.
  def attach_contacts
    vcards.first(10).each do |card|
      name = card[/^FN[^:\n]*:(.+)$/, 1].to_s.strip
      phone = card[/waid=(\d+)/, 1].presence || card[/^TEL[^:\n]*:(.+)$/, 1].to_s.gsub(/[^\d+]/, '')
      @message.content ||= name.presence
      @message.attachments.new(
        account_id: @message.account_id,
        file_type: :contact,
        fallback_title: phone.to_s.first(255),
        meta: { first_name: name.first(255), last_name: '' }
      )
    end
  end

  def attachment_type(content_type)
    case content_type.to_s
    when %r{\Aimage/} then :image
    when %r{\Aaudio/} then :audio
    when %r{\Avideo/} then :video
    else :file
    end
  end

  def log_media_problem(reason)
    Rails.logger.warn "[WAHA] Media of message #{message_id} on channel #{channel.id} not downloaded: #{reason.to_s.truncate(200)}"
  end
end
