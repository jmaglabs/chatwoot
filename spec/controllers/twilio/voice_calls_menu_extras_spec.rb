require 'rails_helper'

# "Menu de atendimento" part 2: voicemail ("recado"), forward to an external number, own recorded greeting and the
# voicemail when nobody picks up. Twilio is never called: webhooks are signed locally with the inbox auth token and the
# REST API is stubbed (WebMock).
RSpec.describe 'Twilio::VoiceCallsController menu extras', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account, phone_number: '+551140002000', ring_seconds: 20) }
  let(:inbox) { channel.inbox }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Ana') }
  let(:customer_number) { '+5511987650000' }
  let(:calls_url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls" }
  let(:incoming) { { 'CallSid' => 'CA0900', 'From' => customer_number, 'To' => channel.phone_number, 'CallStatus' => 'ringing' } }
  let(:menu) do
    create(:twilio_voice_menu, account: account, name: 'Principal', greeting: 'Tecle 1 para recado, 2 para o plantão.',
                               options: [
                                 { digit: '1', label: 'Recado', action: 'voicemail', message: 'Fale depois do bipe & <já>.' },
                                 { digit: '2', label: 'Plantão', action: 'forward', number: '+55 (11) 99999-0000' },
                                 { digit: '3', label: 'Suporte', action: 'inbox' }
                               ])
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    channel.update!(menu_settings: { menu_id: menu.id })
  end

  def twilio_post(path, params)
    params = params.merge('AccountSid' => channel.account_sid)
    signature = Twilio::Security::RequestValidator.new(channel.auth_token).build_signature_for("http://www.example.com#{path}", params)
    post path, params: params, headers: { 'X-Twilio-Signature' => signature }
  end

  def event_path(event, **query)
    "/twilio/voice/#{channel.webhook_token}/#{event}?#{URI.encode_www_form({ call_id: call.id }.merge(query))}"
  end

  def press(digit)
    twilio_post(event_path('menu', menu_id: menu.id, step: 1), 'CallSid' => 'CA0900', 'Digits' => digit)
  end

  def call
    TwilioVoiceCall.find_by!(provider_call_id: 'CA0900')
  end

  def answer_call
    twilio_post("/twilio/voice/#{channel.webhook_token}/incoming", incoming)
  end

  def customer_hangs_up
    twilio_post("/twilio/voice/#{channel.webhook_token}/status", 'CallSid' => 'CA0900', 'CallStatus' => 'completed', 'CallDuration' => '60')
  end

  describe 'voicemail key' do
    before { answer_call }

    it 'records the message after the escaped prompt, without ringing anybody' do
      expect { press('1') }.not_to have_enqueued_job(TwilioVoice::RingTimeoutJob)

      expect(response.body).to include('<Record', 'maxLength="120"', 'finishOnKey="#"', 'playBeep="true"',
                                       'Fale depois do bipe &amp; &lt;já&gt;.', "voicemail_done?call_id=#{call.id}",
                                       "recording?call_id=#{call.id}")
      expect(call).to have_attributes(status: 'in_progress', agent_id: nil)
      expect(call.details['menu']).to include('state' => 'voicemail', 'outcome' => 'voicemail')
      expect(call.message.content).to eq("Call in progress · #{customer_number} is leaving a message · chose 1 · Recado")
    end

    it 'thanks, keeps the recording and ends as missed with the notice for the team' do
      press('1')
      twilio_post(event_path('voicemail_done'), 'CallSid' => 'CA0900', 'RecordingDuration' => '35')
      expect(response.body).to include('Thank you. Your message was recorded', '<Hangup')

      twilio_post(event_path('recording'), 'RecordingSid' => "RE#{'a' * 32}", 'RecordingStatus' => 'completed',
                                           'RecordingDuration' => '35')
      expect { customer_hangs_up }.to have_enqueued_job(TwilioVoice::MissedCallNoticeJob)

      expect(call).to have_attributes(status: 'missed', recording_sid: "RE#{'a' * 32}", recording_duration: 35)
      expect(call.message.content).to eq("Missed call from #{customer_number} · left a message (0:35) · chose 1 · Recado")
    end

    it 'says it went to the voicemail when the customer hung up before leaving anything' do
      press('1')
      customer_hangs_up

      expect(call.message.content).to start_with("Missed call from #{customer_number} · went to the voicemail")
    end

    it 'gives the same TwiML when Twilio retries the key' do
      press('1')
      first = response.body
      press('1')

      expect(response.body).to eq(first)
    end
  end

  describe 'forward key' do
    before { answer_call }

    it 'dials the external number with the inbox number as caller ID' do
      press('2')

      expect(response.body).to include('<Dial', 'callerId="+551140002000"', 'timeout="20"', '<Number>+5511999990000</Number>',
                                       "forward_done?call_id=#{call.id}")
      expect(call.details['menu']).to include('state' => 'forwarding', 'forward_number' => '+5511999990000')
      expect(call.message.content).to start_with('Call in progress · forwarded to +5511999990000')
    end

    it 'counts an answered forward as answered, once' do
      press('2')
      twilio_post(event_path('forward_done'), 'CallSid' => 'CA0900', 'DialCallStatus' => 'completed', 'DialCallDuration' => '42')
      first = response.body
      twilio_post(event_path('forward_done'), 'CallSid' => 'CA0900', 'DialCallStatus' => 'completed', 'DialCallDuration' => '42')

      expect(response.body).to eq(first)
      expect(first).to include('<Hangup')
      expect { customer_hangs_up }.not_to have_enqueued_job(TwilioVoice::MissedCallNoticeJob)
      expect(call.status).to eq('completed')
      expect(call.details['menu']['outcome']).to eq('forwarded')
      expect(call.message.content).to start_with('Incoming call · ').and include('forwarded to +5511999990000')
    end

    it 'falls into the missed call when nobody answers the external number' do
      press('2')
      twilio_post(event_path('forward_done'), 'CallSid' => 'CA0900', 'DialCallStatus' => 'no-answer')

      expect(response.body).to include('No agent is available right now', '<Hangup')
      expect { customer_hangs_up }.to have_enqueued_job(TwilioVoice::MissedCallNoticeJob)
      expect(call.message.content).to start_with("Missed call from #{customer_number} · nobody answered at +5511999990000")
    end

    it 'goes to the voicemail when nobody answers and the inbox wants a message' do
      channel.update!(menu_settings: { no_answer: 'voicemail', no_answer_message: 'Deixe seu recado.' })
      press('2')
      twilio_post(event_path('forward_done'), 'CallSid' => 'CA0900', 'DialCallStatus' => 'busy')

      expect(response.body).to include('Deixe seu recado.', '<Record')
      expect(call.details['menu']).to include('state' => 'voicemail', 'voicemail_reason' => 'forward_unanswered')
    end

    it 'ignores a forward result for a call that is not forwarding' do
      twilio_post(event_path('forward_done'), 'CallSid' => 'CA0900', 'DialCallStatus' => 'completed', 'DialCallDuration' => '9')

      expect(response.body).to include('<Gather')
      expect(call.answered_at).to be_nil
    end
  end

  describe 'own recorded greeting' do
    it 'plays the recording instead of the greeting text' do
      menu.greeting_audio.attach(io: StringIO.new('ID3 fake audio'), filename: 'saudacao.mp3', content_type: 'audio/mpeg')
      answer_call

      expect(response.body).to include('<Gather', '<Play>', 'saudacao.mp3')
      expect(response.body).not_to include('Tecle 1 para recado')
    end
  end

  describe 'nobody picks up after the key' do
    before do
      answer_call
      press('3')
    end

    it 'keeps the missed call by default' do
      stub_request(:post, "#{calls_url}/CA0900.json").to_return(status: 200, body: { sid: 'CA0900' }.to_json)
      travel_to(25.seconds.from_now) { TwilioVoice::RingTimeoutJob.perform_now(call.id) }

      expect(call.status).to eq('missed')
    end

    it 'takes the customer out of the waiting room to leave a message when the inbox wants it' do
      channel.update!(menu_settings: { no_answer: 'voicemail' })
      redirect = stub_request(:post, "#{calls_url}/CA0900.json")
                 .with { |request| URI.decode_www_form(request.body).to_h['Twiml'].to_s.include?('<Record') }
                 .to_return(status: 200, body: { sid: 'CA0900' }.to_json)
      travel_to(25.seconds.from_now) { TwilioVoice::RingTimeoutJob.perform_now(call.id) }

      expect(redirect).to have_been_requested
      expect(call).to have_attributes(status: 'in_progress', agent_id: nil)
      expect(call.details['menu']).to include('state' => 'voicemail', 'voicemail_reason' => 'no_answer')

      twilio_post(event_path('conference'), 'StatusCallbackEvent' => 'conference-end', 'FriendlyName' => call.conference_name)
      expect(call.status).to eq('in_progress')
      expect { customer_hangs_up }.to have_enqueued_job(TwilioVoice::MissedCallNoticeJob)
      expect(call.status).to eq('missed')
    end

    it 'ends the call as missed when Twilio refuses the redirect' do
      channel.update!(menu_settings: { no_answer: 'voicemail' })
      stub_request(:post, "#{calls_url}/CA0900.json").to_return(status: 404, body: { code: 20_404, message: 'gone' }.to_json)
      travel_to(25.seconds.from_now) { TwilioVoice::RingTimeoutJob.perform_now(call.id) }

      expect(call.status).to eq('missed')
    end
  end
end
