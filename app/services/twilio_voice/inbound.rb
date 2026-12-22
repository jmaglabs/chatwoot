# A customer calls the number of a "Ligação (Twilio)" inbox (Voice URL of the number).
#
#   twiml = TwilioVoice::Inbound.new(channel: channel, params: twilio_params).perform
#
# The customer waits in a conference with hold music while the inbox agents get the
# `twilio_voice_call.ringing` push. The first agent who accepts (API `accept`) joins it from the
# browser; nobody in `ring_seconds` and RingTimeoutJob plays a short message and hangs up.
# With "Atendimento por voz com IA" on and ready (TwilioVoice::Ai::Setup), the AI answers first
# (TwilioVoice::Twiml.ai_stream): the call is in_progress with details['ai'] and no agent, and rings the
# agents only when the AI passes it on (TwilioVoice::Ai::Done).
# With a "Menu de atendimento" on (TwilioVoice::MenuFlow), the menu answers first, before the AI: the call is in_progress
# with details['menu'] while the customer chooses, and the key decides who rings (or the AI).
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
    return retried(existing) if existing

    contact, conversation = resolve_conversation
    return TwilioVoice::Twiml.reject if contact.blocked?

    answer_first(contact, conversation) || ring_agents(contact, conversation)
  end

  private

  # Twilio retried the webhook of a call already created: the same answer, never a second call.
  def retried(existing)
    return TwilioVoice::MenuFlow.new(existing).current_twiml if existing.in_menu?

    existing.live? ? TwilioVoice::Twiml.customer_waits(existing) : TwilioVoice::Twiml.hangup
  end

  # The menu, else the AI, answers before anybody rings. Only people talk to who is in the blacklist,
  # and the AI never to a contact with the AI blocked (TwilioVoice::MenuFlow#hand_to_ai checks it too).
  def answer_first(contact, conversation)
    return if ContactBlacklist.blocked?(contact)

    menu = TwilioVoice::MenuFlow.entry(@channel)
    return answer_with_menu(contact, conversation, menu) if menu

    setup = TwilioVoice::Ai::Setup.new(channel: @channel, conversation: conversation)
    answer_with_ai(contact, conversation, setup) if ai_may_answer?(contact) && ai_ready?(setup)
  end

  def ring_agents(contact, conversation)
    call = create_call!(contact, conversation)
    TwilioVoice::Notifier.new(call).ringing!
    TwilioVoice::RingTimeoutJob.set(wait: @channel.ring_seconds.seconds).perform_later(call.id)
    TwilioVoice::Twiml.customer_waits(call)
  end

  # Only people talk to a contact with the AI blocked (the menu, which is no AI, still plays).
  def ai_may_answer?(contact)
    !ContactBlacklist.blocked?(contact) && !CrmContactAiBlock.blocked?(contact)
  end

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

  def ai_ready?(setup)
    return false unless setup.settings.enabled?

    problem = setup.problem
    Rails.logger.info("[TWILIO_VOICE_AI] not answering channel_id=#{@channel.id} code=#{problem}") if problem
    problem.nil?
  end

  def answer_with_ai(contact, conversation, setup)
    ai = { 'state' => 'answering', 'agent_id' => setup.agent.id, 'agent_name' => setup.agent.name, 'started_at' => Time.current.to_i }
    call = create_call!(contact, conversation, status: 'in_progress', details: { 'ai' => ai })
    TwilioVoice::Notifier.new(call).updated!
    TwilioVoice::Twiml.ai_stream(call, TwilioVoice::Ai::StreamToken.issue(call))
  end

  def answer_with_menu(contact, conversation, entry)
    call = create_call!(contact, conversation, status: 'in_progress', details: { 'menu' => { 'state' => 'starting' } })
    twiml = TwilioVoice::MenuFlow.new(call).start(entry)
    TwilioVoice::Notifier.new(call).updated!
    twiml
  end

  def create_call!(contact, conversation, status: 'ringing', details: {})
    TwilioVoiceCall.create!(
      account_id: inbox.account_id, inbox: inbox, contact: contact, conversation: conversation,
      direction: 'inbound', status: status, provider_call_id: call_sid, customer_call_sid: call_sid,
      from_number: from_number, to_number: @params['To'].to_s, twilio_status: @params['CallStatus'],
      conference_name: "cw-#{SecureRandom.hex(12)}", details: details
    )
  end
end
