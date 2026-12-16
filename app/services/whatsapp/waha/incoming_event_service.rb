# Turns WAHA webhook events into Chatwoot data:
# - message / message.any: see Whatsapp::Waha::IncomingMessageService;
# - message.ack: delivery and read receipts of messages sent from Chatwoot;
# - session.status: connection state of the inbox.
class Whatsapp::Waha::IncomingEventService
  MESSAGE_EVENTS = %w[message message.any].freeze
  # https://waha.devlike.pro/docs/how-to/events/#messageack
  ACK_STATUSES = { -1 => :failed, 1 => :sent, 2 => :delivered, 3 => :read, 4 => :read }.freeze

  attr_reader :channel, :event

  def self.chat_id_for(event)
    payload = event.is_a?(Hash) ? event['payload'] : nil
    return unless payload.is_a?(Hash)

    payload['fromMe'] ? payload['to'] : payload['from']
  end

  def initialize(channel:, event:)
    @channel = channel
    @event = event
  end

  def perform
    case event['event']
    when *MESSAGE_EVENTS then Whatsapp::Waha::IncomingMessageService.new(channel: channel, event: event).perform
    when 'message.ack' then process_ack
    when 'session.status' then channel.waha_session_service.apply_status!(payload['status'].to_s, event['me'])
    end
  end

  private

  def payload
    @payload ||= event['payload'].is_a?(Hash) ? event['payload'] : {}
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
