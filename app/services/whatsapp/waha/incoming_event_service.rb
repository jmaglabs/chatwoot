# Turns WAHA webhook events into Chatwoot data:
# - message / message.any: see Whatsapp::Waha::IncomingMessageService;
# - message.edited / message.revoked: see Whatsapp::Waha::MessageUpdateService;
# - message.reaction: see MessageReactions::IncomingService;
# - message.ack: delivery and read receipts of messages sent from Chatwoot;
# - session.status: connection state of the inbox;
# - group.v2.join / group.v2.update: name of a WhatsApp group (Whatsapp::Waha::GroupResolver).
class Whatsapp::Waha::IncomingEventService
  MESSAGE_EVENTS = %w[message message.any].freeze
  UPDATE_EVENTS = %w[message.edited message.revoked].freeze
  GROUP_EVENTS = %w[group.v2.join group.v2.update].freeze
  # https://waha.devlike.pro/docs/how-to/events/#messageack
  ACK_STATUSES = { -1 => :failed, 1 => :sent, 2 => :delivered, 3 => :read, 4 => :read }.freeze

  attr_reader :channel, :event

  def self.chat_id_for(event)
    payload = event.is_a?(Hash) ? event['payload'] : nil
    return unless payload.is_a?(Hash)

    # In a group, "from" or "to" (by engine, and when the message is ours) holds the group; the person goes in "participant".
    group = [payload['from'], payload['to']].find { |id| Whatsapp::Waha::ChatId.group?(id) }
    return group if group

    return payload['from'] unless payload['fromMe']

    # WEBJS sends a message typed on the phone from the linked account to the contact; GOWS and
    # NOWEB keep the contact chat in "from" and leave "to" empty on one to one chats.
    payload['to'].presence || payload['from']
  end

  def initialize(channel:, event:)
    @channel = channel
    @event = event
  end

  def perform
    case event['event']
    when *MESSAGE_EVENTS then Whatsapp::Waha::IncomingMessageService.new(channel: channel, event: event).perform
    when *UPDATE_EVENTS then Whatsapp::Waha::MessageUpdateService.new(channel: channel, event: event).perform
    when 'message.reaction' then process_reaction
    when 'message.ack' then process_ack
    when 'session.status' then channel.waha_session_service.apply_status!(payload['status'].to_s, event['me'])
    when *GROUP_EVENTS then Whatsapp::Waha::GroupResolver.rename(channel, payload['group'])
    end
  end

  private

  def payload
    @payload ||= event['payload'].is_a?(Hash) ? event['payload'] : {}
  end

  # https://waha.devlike.pro/docs/how-to/events/#messagereaction
  def process_reaction
    reaction = payload['reaction']
    return unless reaction.is_a?(Hash) && payload['id'].present?

    MessageReactions::IncomingService.new(message: reacted_message(reaction['messageId'].to_s), side: payload['fromMe'] ? :business : :customer)
                                     .perform(emoji: reaction['text'], source_id: Whatsapp::Waha::ChatId.short_id(payload['id']),
                                              reacted_at: Time.zone.at(payload['timestamp'].to_i))
  end

  def reacted_message(message_id)
    return if message_id.blank?

    messages = channel.inbox.messages
    messages.where(source_id: message_id).min_by(&:id) ||
      Whatsapp::Waha::ChatId.last_by_short_id(messages.where(created_at: 30.days.ago..), message_id)
  end

  def process_ack
    status = ACK_STATUSES[payload['ack'].to_i]
    message_id = payload['id'].to_s
    return if status.blank? || message_id.blank?

    message = acked_message(message_id)
    return if message.blank?

    Messages::StatusUpdateService.new(message, status, status == :failed ? payload['ackName'].presence : nil).perform
  end

  # Ack ids may use a different serialisation than the id returned on send; the short id is shared.
  def acked_message(message_id)
    outgoing = channel.inbox.messages.where(message_type: :outgoing)
    outgoing.find_by(source_id: message_id) ||
      Whatsapp::Waha::ChatId.last_by_short_id(outgoing.where(created_at: 7.days.ago..), message_id)
  end
end
