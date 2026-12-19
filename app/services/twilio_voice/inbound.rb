# A customer calls the number of a "Ligação (Twilio)" inbox (Voice URL of the number).
#
#   twiml = TwilioVoice::Inbound.new(channel: channel, params: twilio_params).perform
#
# The customer waits in a conference with hold music while the inbox agents get the
# `twilio_voice_call.ringing` push. The first agent who accepts (API `accept`) joins it from the
# browser; nobody in `ring_seconds` and RingTimeoutJob plays a short message and hangs up.
# Twilio retries the same CallSid on errors: the call is created once.
class TwilioVoice::Inbound
  # Numbers Twilio shows for a caller who hid theirs or whose number did not come: the words ANONYMOUS, BLOCKED,
  # RESTRICTED, UNKNOWN and UNAVAILABLE typed on a keypad.
  HIDDEN_NUMBERS = %w[+266696687 +2562533 +7378742833 +8656696 +86282452253].freeze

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

  def resolve_conversation
    TwilioVoice::ConversationResolver.new(inbox: inbox, number: hidden_caller? ? "hidden:#{call_sid}" : from_number,
                                          name: @params['CallerName'].presence || hidden_caller_name).perform
  end

  # Hidden caller IDs ("anonymous", "Restricted", Twilio's "+266696687") still ring. Each call gets a
  # contact of its own, so calls of different people never share a conversation.
  def hidden_caller?
    HIDDEN_NUMBERS.include?(from_number) || !Channel::TwilioVoice::E164.match?(from_number)
  end

  def hidden_caller_name
    I18n.t('twilio_voice_calls.hidden_caller', locale: account_locale) if hidden_caller?
  end

  def account_locale
    locale = inbox.account.locale.to_s.tr('-', '_')
    I18n.available_locales.map(&:to_s).include?(locale) ? locale : I18n.default_locale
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
