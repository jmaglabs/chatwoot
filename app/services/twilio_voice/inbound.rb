# A customer calls the number of a "Ligação (Twilio)" inbox (Voice URL of the number).
#
#   twiml = TwilioVoice::Inbound.new(channel: channel, params: twilio_params).perform
#
# The customer waits in a conference with hold music while the inbox agents get the
# `twilio_voice_call.ringing` push. The first agent who accepts (API `accept`) joins it from the
# browser; nobody in `ring_seconds` and RingTimeoutJob plays a short message and hangs up.
# Twilio retries the same CallSid on errors: the call is created once.
class TwilioVoice::Inbound
  def initialize(channel:, params:)
    @channel = channel
    @params = params
  end

  def perform
    existing = TwilioVoiceCall.find_by(provider_call_id: call_sid)
    return TwilioVoice::Twiml.customer_waits(existing) if existing&.live?
    return TwilioVoice::Twiml.hangup if existing

    contact, conversation = resolve_conversation
    return TwilioVoice::Twiml.reject if contact.blocked?

    call = create_call!(contact, conversation)
    TwilioVoice::Notifier.new(call).ringing!
    TwilioVoice::RingTimeoutJob.set(wait: @channel.ring_seconds.seconds).perform_later(call.id)
    TwilioVoice::Twiml.customer_waits(call)
  end

  private

  def inbox
    @channel.inbox
  end

  def call_sid
    @params['CallSid'].to_s
  end

  def from_number
    @params['From'].to_s.strip
  end

  # Hidden caller IDs ("anonymous", "+266696687") still ring; they just get a contact of their own.
  def resolve_conversation
    TwilioVoice::ConversationResolver.new(inbox: inbox, number: from_number.presence || 'anonymous',
                                          name: @params['CallerName'].presence).perform
  end

  def create_call!(contact, conversation)
    TwilioVoiceCall.create!(
      account_id: inbox.account_id, inbox: inbox, contact: contact, conversation: conversation,
      direction: 'inbound', status: 'ringing', provider_call_id: call_sid, customer_call_sid: call_sid,
      from_number: from_number, to_number: @params['To'].to_s, twilio_status: @params['CallStatus'],
      conference_name: "cw-#{SecureRandom.hex(12)}"
    )
  end
end
