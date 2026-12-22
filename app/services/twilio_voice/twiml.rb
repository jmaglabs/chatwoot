# TwiML answered to Twilio for a "Ligação (Twilio)" inbox. Built with twilio-ruby so every value is escaped.
#
#   customer_waits(call)  received call: the customer waits in a 2-person conference (hold music)
#                         until an agent accepts; the conference ends when the customer leaves
#   agent_joins(call)     the agent who accepted joins that conference from the browser
#   dial_number(call)     agent's browser calls the customer's number with the inbox number as caller ID
#   ai_stream(call, token) the AI answers: Twilio streams the audio to TwilioVoice::Ai::StreamEndpoint; when the
#                         stream ends Twilio asks the <Connect action> (TwilioVoice::Ai::Done) what comes next
#   menu(call, menu, step:, prefix:)
#                         "Menu de atendimento": the greeting inside a one-key <Gather>; its action
#                         (TwilioVoice::MenuFlow#answer) gets the key, or nothing after the timeout
#                         (an own recording of the menu plays with <Play> instead of the greeting text)
#   voicemail(call, prompt) the customer leaves a message after the beep (<Record>); the file arrives on the
#                         recording callback like the recording of a talk
#   forward(call, number) calls an external number with the inbox number as caller ID; its <Dial action>
#                         (TwilioVoice::MenuFlow#forward_done) says what comes after
#   say_and_hangup(text, locale) a message of the menu, then hang up
#   unavailable(locale)   nobody answered: short message, then hang up
#   hangup / reject
module TwilioVoice::Twiml # rubocop:disable Metrics/ModuleLength
  CONFERENCE_EVENTS = 'start end join leave'.freeze
  VOICEMAIL_SECONDS = 120
  NUMBER_EVENTS = 'initiated ringing answered completed'.freeze
  VOICES = { 'pt' => ['Polly.Camila', 'pt-BR'], 'en' => ['Polly.Joanna', 'en-US'] }.freeze

  module_function

  def customer_waits(call)
    channel = call.channel
    response do |twiml|
      twiml.dial do |dial|
        dial.conference(call.conference_name, **conference_options(call, channel, start_on_enter: false))
      end
    end
  end

  def agent_joins(call)
    channel = call.channel
    response do |twiml|
      twiml.dial do |dial|
        dial.conference(call.conference_name, **conference_options(call, channel, start_on_enter: true))
      end
    end
  end

  def dial_number(call)
    channel = call.channel
    options = { caller_id: channel.phone_number, timeout: channel.ring_seconds, answer_on_bridge: true,
                action: channel.callback_url('dial_complete', call) }
    options.merge!(recording_options(call, channel, record: 'record-from-answer-dual')) if channel.recording_enabled?
    response do |twiml|
      twiml.dial(**options) do |dial|
        dial.number(call.to_number, status_callback: channel.callback_url('status', call), status_callback_event: NUMBER_EVENTS)
      end
    end
  end

  def ai_stream(call, token)
    channel = call.channel
    response do |twiml|
      twiml.connect(action: channel.callback_url('ai_done', call)) do |connect|
        connect.stream(url: channel.media_stream_url) { |stream| stream.parameter(name: 'token', value: token) }
      end
    end
  end

  def unavailable(locale)
    say_and_hangup(I18n.with_locale(locale) { I18n.t('twilio_voice_calls.unavailable') }, locale)
  end

  # actionOnEmptyResult: the action also hears "nothing was pressed", so retries and the fallback are decided there.
  # The <Redirect> after it is the same answer in case Twilio ever goes on to the next verb.
  def menu(call, menu, step:, prefix: nil)
    voice, language = voice_for(TwilioVoice::Notifier.new(call).locale)
    url = call.channel.callback_url('menu', call, menu_id: menu.id, step: step)
    response do |twiml|
      twiml.gather(input: 'dtmf', num_digits: 1, timeout: menu.timeout_seconds, action: url, method: 'POST',
                   action_on_empty_result: true) do |gather|
        gather.say(message: prefix, voice: voice, language: language) if prefix.present?
        audio = menu.greeting_audio_url
        audio ? gather.play(url: audio) : gather.say(message: menu.greeting, voice: voice, language: language)
      end
      twiml.redirect(url, method: 'POST')
    end
  end

  # A key press (#) or 5 s of silence ends the message; the <Record action> only thanks and hangs up.
  def voicemail(call, prompt)
    channel = call.channel
    voice, language = voice_for(TwilioVoice::Notifier.new(call).locale)
    response do |twiml|
      twiml.say(message: prompt, voice: voice, language: language) if prompt.present?
      twiml.record(max_length: VOICEMAIL_SECONDS, timeout: 5, finish_on_key: '#', play_beep: true, trim: 'trim-silence',
                   action: channel.callback_url('voicemail_done', call), method: 'POST',
                   recording_status_callback: channel.callback_url('recording', call), recording_status_callback_event: 'completed')
      twiml.hangup
    end
  end

  def forward(call, number)
    channel = call.channel
    options = { caller_id: channel.phone_number, timeout: channel.ring_seconds, answer_on_bridge: true,
                action: channel.callback_url('forward_done', call), method: 'POST' }
    options.merge!(recording_options(call, channel, record: 'record-from-answer-dual')) if channel.recording_enabled?
    response do |twiml|
      twiml.dial(**options) { |dial| dial.number(number) }
    end
  end

  def say_and_hangup(text, locale)
    voice, language = voice_for(locale)
    response do |twiml|
      twiml.say(message: text, voice: voice, language: language) if text.present?
      twiml.hangup
    end
  end

  def voice_for(locale)
    VOICES.fetch(locale.to_s.split(/[-_]/).first, VOICES['en'])
  end

  def hangup
    response(&:hangup)
  end

  def reject
    response(&:reject)
  end

  def response
    twiml = Twilio::TwiML::VoiceResponse.new
    yield twiml
    twiml.to_s
  end

  def conference_options(call, channel, start_on_enter:)
    options = { start_conference_on_enter: start_on_enter, end_conference_on_exit: true, max_participants: 2, beep: false,
                status_callback: channel.callback_url('conference', call), status_callback_event: CONFERENCE_EVENTS }
    return options unless channel.recording_enabled?

    # Recording starts when the conference starts, i.e. when the agent joins (no hold music in it).
    options.merge(recording_options(call, channel, record: 'record-from-start'))
  end

  def recording_options(call, channel, record:)
    { record: record, recording_status_callback: channel.callback_url('recording', call),
      recording_status_callback_event: 'completed' }
  end
end
