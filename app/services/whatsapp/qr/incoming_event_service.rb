# Applies one normalized event of a QR provider (see Whatsapp::Qr::BaseAdapter): new messages,
# delivery and read ticks of the messages sent from Chatwoot, and the connection state.
class Whatsapp::Qr::IncomingEventService
  RECEIPT_STATUSES = %w[sent delivered read failed].freeze

  attr_reader :channel, :event

  def initialize(channel:, event:)
    @channel = channel
    @event = event
  end

  def perform
    case event['type']
    when 'message' then Whatsapp::Qr::IncomingMessageService.new(channel: channel, event: event).perform
    when 'reaction' then receive_reaction
    when 'status' then apply_receipt
    when 'connection'
      channel.qr_session_service.apply_status!(event['status'].to_s, me_phone: event['me_phone'], me_name: event['me_name'])
    end
  end

  private

  def receive_reaction
    message = channel.inbox.messages.where(source_id: event['message_id']).min_by(&:id) if event['message_id'].present?
    MessageReactions::IncomingService.new(message: message, side: event['from_me'] ? :business : :customer)
                                     .perform(emoji: event['emoji'], source_id: event['id'], reacted_at: Time.zone.at(event['reacted_at'].to_i))
  end

  def apply_receipt
    status = event['status'].to_s
    ids = Array(event['ids']).map(&:to_s).compact_blank.first(50)
    return if ids.empty? || RECEIPT_STATUSES.exclude?(status)

    channel.inbox.messages.where(message_type: :outgoing, source_id: ids, created_at: 30.days.ago..).find_each do |message|
      Messages::StatusUpdateService.new(message, status, status == 'failed' ? event['error'] : nil).perform
    end
  end
end
