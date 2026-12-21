# Processes a webhook of a QR provider inbox (Webhooks::WhatsappQrController): the adapter turns it
# into normalized events, applied by Whatsapp::Qr::IncomingEventService.
class Webhooks::WhatsappQrEventsJob < MutexApplicationJob
  # Messages sent from Chatwoot may come back as "from me" before the send stores their id; waiting
  # a little lets the duplicate check see that id.
  OWN_MESSAGE_DELAY = 5.seconds

  queue_as :low
  retry_on_lock_conflict wait: 2.seconds, attempts: 20, on_exhaustion: :process_without_lock

  def perform(channel_id, payload, delayed = false) # rubocop:disable Style/OptionalBooleanParameter
    channel = active_channel(channel_id)
    return if channel.blank?

    events = Whatsapp::Qr::Providers.adapter_for(channel).events(payload)
    return self.class.set(wait: OWN_MESSAGE_DELAY).perform_later(channel_id, payload, true) if !delayed && own_message?(events)

    events.each { |event| process_with_lock(channel, event) }
  end

  def process_without_lock(channel_id, payload, *)
    channel = active_channel(channel_id)
    return if channel.blank?

    Whatsapp::Qr::Providers.adapter_for(channel).events(payload).each { |event| process(channel, event) }
  end

  private

  def own_message?(events)
    events.any? { |event| event['type'] == 'message' && event['from_me'] == true }
  end

  # Media of one album arrives as separate events; serialise per chat so they share a conversation.
  def process_with_lock(channel, event)
    return process(channel, event) unless event['type'] == 'message'

    key = format(::Redis::Alfred::WHATSAPP_MESSAGE_MUTEX, inbox_id: channel.inbox.id, sender_id: event['chat'])
    with_lock(key, 30.seconds) { process(channel, event) }
  end

  def process(channel, event)
    Whatsapp::Qr::IncomingEventService.new(channel: channel, event: event).perform
  end

  def active_channel(channel_id)
    channel = Channel::Whatsapp.find_by(id: channel_id, provider: Whatsapp::Qr::Providers::KEYS)
    channel if channel&.inbox.present? && channel.account.active?
  end
end
