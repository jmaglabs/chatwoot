class Webhooks::WahaEventsJob < MutexApplicationJob
  MESSAGE_EVENTS = %w[message message.any].freeze

  queue_as :low
  # Same budget as Webhooks::WhatsappEventsJob: retries must outlast the 30s lock.
  retry_on_lock_conflict wait: 2.seconds, attempts: 20, on_exhaustion: :process_without_lock

  def perform(channel_id, event)
    channel = Channel::Whatsapp.find_by(id: channel_id, provider: 'waha')
    return if inactive?(channel)

    chat_id = Whatsapp::Waha::IncomingEventService.chat_id_for(event)
    return process(channel, event) unless MESSAGE_EVENTS.include?(event['event']) && chat_id.present?

    # Media of one album arrives as separate events; serialise per chat so they share a conversation.
    key = format(::Redis::Alfred::WHATSAPP_MESSAGE_MUTEX, inbox_id: channel.inbox.id, sender_id: chat_id)
    with_lock(key, 30.seconds) { process(channel, event) }
  end

  def process_without_lock(channel_id, event)
    channel = Channel::Whatsapp.find_by(id: channel_id, provider: 'waha')
    return if inactive?(channel)

    process(channel, event)
  end

  private

  def process(channel, event)
    Whatsapp::Waha::IncomingEventService.new(channel: channel, event: event).perform
  end

  def inactive?(channel)
    channel.blank? || channel.inbox.blank? || !channel.account.active?
  end
end
