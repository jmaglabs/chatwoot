require 'rails_helper'

# Twilio is never called: webhooks are signed locally with the inbox auth token, like Twilio does.
RSpec.describe 'Twilio::VoiceCallsController', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:channel) { create(:channel_twilio_voice, account: account, phone_number: '+551140001000') }
  let(:inbox) { channel.inbox }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Ana') }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:customer_number) { '+5511987654321' }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:inbox_member, inbox: inbox, user: other_agent)
  end

  def twilio_post(path, params, token = channel.auth_token)
    params = params.merge('AccountSid' => channel.account_sid) unless params.key?('AccountSid')
    signature = Twilio::Security::RequestValidator.new(token).build_signature_for("http://www.example.com#{path}", params)
    post path, params: params, headers: { 'X-Twilio-Signature' => signature }
  end

  def event_path(event, call = nil)
    "/twilio/voice/#{channel.webhook_token}/#{event}#{"?call_id=#{call.id}" if call}"
  end

  describe 'incoming call' do
    let(:params) { { 'CallSid' => 'CA0001', 'From' => customer_number, 'To' => channel.phone_number, 'CallStatus' => 'ringing' } }

    it 'puts the customer in a waiting conference and rings the inbox agents' do
      expect { twilio_post(event_path('incoming'), params) }.to have_enqueued_job(ActionCableBroadcastJob)
        .with(array_including(agent.pubsub_token, other_agent.pubsub_token), 'twilio_voice_call.ringing', anything)
        .and have_enqueued_job(TwilioVoice::RingTimeoutJob)

      call = TwilioVoiceCall.last
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('<Conference', 'startConferenceOnEnter="false"', 'endConferenceOnExit="true"', call.conference_name)
      expect(response.body).not_to include('record=')
      expect(call).to have_attributes(direction: 'inbound', status: 'ringing', from_number: customer_number, inbox_id: inbox.id)
      expect([call.contact.phone_number, call.conversation.inbox]).to eq([customer_number, inbox])
      expect(call.message.content).to eq("Incoming call from #{customer_number}: ringing")
    end

    it 'rings everyone who can answer, whatever their status' do
      offline_admin = create(:user, account: account, role: :administrator)
      create(:user, account: account, role: :agent)
      agent.account_users.first.update!(availability: :online)
      other_agent.account_users.first.update!(availability: :busy)
      offline_admin.account_users.first.update!(availability: :offline)

      expect { twilio_post(event_path('incoming'), params) }.to have_enqueued_job(ActionCableBroadcastJob)
        .with(contain_exactly(agent.pubsub_token, other_agent.pubsub_token, offline_admin.pubsub_token), 'twilio_voice_call.ringing', anything).once
    end

    it 'records the conference only when the inbox turned recording on' do
      channel.update!(recording_enabled: true)
      twilio_post(event_path('incoming'), params)

      expect(response.body).to include('record="record-from-start"', 'recordingStatusCallback=')
    end

    it 'does not create the call twice when Twilio retries' do
      2.times { twilio_post(event_path('incoming'), params) }

      expect(TwilioVoiceCall.where(provider_call_id: 'CA0001').count).to eq(1)
      expect(response.body).to include('<Conference')
    end

    it 'logs the call in the open conversation of a known contact' do
      contact = create(:contact, account: account, phone_number: customer_number)
      contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: customer_number)
      conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)

      twilio_post(event_path('incoming'), params)

      expect(TwilioVoiceCall.last.conversation).to eq(conversation)
    end

    it 'gives each hidden caller a contact of their own' do
      twilio_post(event_path('incoming'), params.merge('From' => 'anonymous'))
      twilio_post(event_path('incoming'), params.merge('CallSid' => 'CA0002', 'From' => '+266696687'))

      first, second = TwilioVoiceCall.order(:id).to_a
      expect(response).to have_http_status(:ok)
      expect(first.contact).not_to eq(second.contact)
      expect(first.conversation).not_to eq(second.conversation)
      expect([first.contact.name, first.contact.phone_number]).to eq(['Hidden number', nil])
    end

    it 'rejects blocked contacts' do
      create(:contact, account: account, phone_number: customer_number, blocked: true)

      twilio_post(event_path('incoming'), params)

      expect(response.body).to include('<Reject')
      expect(TwilioVoiceCall.count).to eq(0)
    end

    it 'refuses a bad signature' do
      twilio_post(event_path('incoming'), params, 'wrong-token')

      expect(response).to have_http_status(:forbidden)
      expect(TwilioVoiceCall.count).to eq(0)
    end

    it 'refuses another Twilio account' do
      twilio_post(event_path('incoming'), params.merge('AccountSid' => "AC#{SecureRandom.hex(16)}"))

      expect(response).to have_http_status(:forbidden)
    end

    it 'returns 404 for an unknown inbox token' do
      post '/twilio/voice/unknown-token/incoming', params: params

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'agent browser connects (TwiML App)' do
    let(:identity) { "client:#{Channel::TwilioVoice.identity_for(agent, account.id)}" }

    it 'dials the customer for the agent who started the outbound call' do
      call = create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'dialing', agent: agent,
                                        provider_call_id: 'pending-1', customer_call_sid: nil, to_number: customer_number)

      twilio_post('/twilio/voice/outbound', 'CallId' => call.id.to_s, 'CallSid' => 'CAparent', 'From' => identity)

      expect(response.body).to include('<Number', customer_number, "callerId=\"#{channel.phone_number}\"", 'answerOnBridge="true"')
      expect(call.reload.provider_call_id).to eq('CAparent')
    end

    it 'hangs up when another agent uses the call id' do
      call = create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'dialing', agent: agent,
                                        provider_call_id: 'pending-2', to_number: customer_number)
      other_identity = "client:#{Channel::TwilioVoice.identity_for(other_agent, account.id)}"

      twilio_post('/twilio/voice/outbound', 'CallId' => call.id.to_s, 'CallSid' => 'CAx', 'From' => other_identity)

      expect(response.body).to include('<Hangup')
      expect(response.body).not_to include('<Number')
      expect(call.reload.provider_call_id).to eq('pending-2')
    end

    it 'does not dial a second time with a replayed request' do
      call = create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'dialing', agent: agent,
                                        provider_call_id: 'pending-3', to_number: customer_number)
      twilio_post('/twilio/voice/outbound', 'CallId' => call.id.to_s, 'CallSid' => 'CAfirst', 'From' => identity)
      twilio_post('/twilio/voice/outbound', 'CallId' => call.id.to_s, 'CallSid' => 'CAsecond', 'From' => identity)

      expect(response.body).to include('<Hangup')
      expect(call.reload.provider_call_id).to eq('CAfirst')
    end

    it 'joins the conference of the received call the agent accepted' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'accepting', agent: agent)

      twilio_post('/twilio/voice/outbound', 'CallId' => call.id.to_s, 'CallSid' => 'CAagent', 'From' => identity)

      expect(response.body).to include(call.conference_name, 'startConferenceOnEnter="true"')
      expect(call.reload.details['agent_call_sid']).to eq('CAagent')
    end

    it 'checks the signature with the auth token of the call inbox' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'accepting', agent: agent)
      other = create(:channel_twilio_voice, account: account)

      twilio_post('/twilio/voice/outbound', { 'CallId' => call.id.to_s, 'CallSid' => 'CAagent', 'From' => identity },
                  other.auth_token)

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'call events' do
    it 'marks an outbound call answered and completes it with the talk time' do
      call = create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'dialing', agent: agent,
                                        provider_call_id: 'CAparent', customer_call_sid: nil, to_number: customer_number)

      twilio_post(event_path('status', call), 'CallSid' => 'CAchild', 'CallStatus' => 'in-progress')
      expect(call.reload).to have_attributes(status: 'in_progress', customer_call_sid: 'CAchild')
      expect(call.answered_at).to be_present

      twilio_post(event_path('status', call), 'CallSid' => 'CAchild', 'CallStatus' => 'completed', 'CallDuration' => '95')
      expect(call.reload).to have_attributes(status: 'completed', duration_seconds: 95)
      expect(response).to have_http_status(:no_content)
    end

    it 'logs a busy number as rejected and answers the Dial action with a hang-up' do
      call = create(:twilio_voice_call, inbox: inbox, direction: 'outbound', status: 'dialing', agent: agent,
                                        provider_call_id: 'CAparent2', to_number: customer_number)

      twilio_post(event_path('dial_complete', call), 'CallSid' => 'CAparent2', 'DialCallStatus' => 'busy', 'DialCallSid' => 'CAc2')

      expect(response.body).to include('<Hangup')
      expect(call.reload).to have_attributes(status: 'rejected', customer_call_sid: 'CAc2', duration_seconds: nil)
    end

    it 'answers a received call when the agent joins the conference and ends it with the conference' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'accepting', agent: agent, provider_call_id: 'CAin')

      twilio_post(event_path('conference', call), 'StatusCallbackEvent' => 'participant-join', 'CallSid' => 'CAin',
                                                  'ConferenceSid' => 'CF1')
      expect(call.reload.status).to eq('accepting')

      twilio_post(event_path('conference', call), 'StatusCallbackEvent' => 'participant-join', 'CallSid' => 'CAagent',
                                                  'ConferenceSid' => 'CF1')
      expect(call.reload.status).to eq('in_progress')

      call.update!(answered_at: 2.minutes.ago)
      twilio_post(event_path('conference', call), 'StatusCallbackEvent' => 'conference-end', 'ConferenceSid' => 'CF1')
      expect(call.reload).to have_attributes(status: 'completed', duration_seconds: be_within(2).of(120))
    end

    it 'logs a customer who hung up while waiting as missed (number status callback, no call_id)' do
      call = create(:twilio_voice_call, inbox: inbox, provider_call_id: 'CAwait')

      twilio_post(event_path('status'), 'CallSid' => 'CAwait', 'CallStatus' => 'completed', 'CallDuration' => '20')

      expect(call.reload).to have_attributes(status: 'missed', duration_seconds: nil)
    end

    it 'keeps the first final status' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'missed', provider_call_id: 'CAdone')

      twilio_post(event_path('status'), 'CallSid' => 'CAdone', 'CallStatus' => 'failed')

      expect(call.reload.status).to eq('missed')
    end

    it 'stores the recording reference' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'completed')
      sid = "RE#{SecureRandom.hex(16)}"

      twilio_post(event_path('recording', call), 'RecordingSid' => sid, 'RecordingStatus' => 'completed', 'RecordingDuration' => '42')

      expect(call.reload).to have_attributes(recording_sid: sid, recording_duration: 42)
    end

    it 'copies the recording to our storage, once even when the callback repeats', :aggregate_failures do
      conversation = create(:conversation, account: account, inbox: inbox)
      call = create(:twilio_voice_call, inbox: inbox, conversation: conversation, status: 'completed')
      sid = "RE#{SecureRandom.hex(16)}"
      stub_request(:get, "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Recordings/#{sid}.mp3")
        .to_return(status: 200, body: 'ID3')
      params = { 'RecordingSid' => sid, 'RecordingStatus' => 'completed', 'RecordingDuration' => '42' }

      perform_enqueued_jobs(only: TwilioVoice::RecordingDownloadJob) { 2.times { twilio_post(event_path('recording', call), params) } }

      expect(call.reload.recordings.sole.download).to eq('ID3')
      expect(call.recording_duration).to eq(42)
      expect(a_request(:get, /Recordings/)).to have_been_made.once
    end

    it 'ignores calls of another inbox' do
      other_call = create(:twilio_voice_call, status: 'ringing')

      twilio_post(event_path('status', other_call), 'CallSid' => other_call.provider_call_id, 'CallStatus' => 'completed')

      expect(response).to have_http_status(:not_found)
      expect(other_call.reload.status).to eq('ringing')
    end
  end

  describe 'call answered by the AI' do
    let(:params) { { 'CallSid' => 'CA0100', 'From' => customer_number, 'To' => channel.phone_number, 'CallStatus' => 'ringing' } }
    let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Sofia') }

    around { |example| with_modified_env(FRONTEND_URL: 'https://chat.example.com') { example.run } }

    before do
      create(:crm_ai_setting, :active, account: account)
      CrmAiAgentInbox.create!(crm_ai_agent: ai_agent, inbox: inbox)
      allow(Crm::Ai::AccountProvider).to receive(:key_for).and_return(instance_double(CrmAiProviderKey, api_key: 'fixture-openai-key',
                                                                                                        api_base_url: nil))
    end

    it 'connects the call to the AI stream instead of ringing the agents' do
      expect { twilio_post(event_path('incoming'), params) }.not_to have_enqueued_job(TwilioVoice::RingTimeoutJob)

      call = TwilioVoiceCall.last
      expect(response.body).to include('<Connect', "ai_done?call_id=#{call.id}",
                                       "url=\"wss://chat.example.com/twilio/voice/#{channel.webhook_token}/media_stream\"",
                                       '<Parameter name="token"')
      expect(response.body).not_to include('<Conference')
      expect(call).to have_attributes(status: 'in_progress', agent_id: nil, answered_at: nil)
      expect(call.details['ai']).to include('state' => 'answering', 'agent_id' => ai_agent.id, 'agent_name' => 'Sofia')
    end

    it 'rings the agents as before when "Quem atende" is "Nenhum"' do
      CrmAiAgentInbox.where(inbox_id: inbox.id).delete_all
      twilio_post(event_path('incoming'), params)

      expect(response.body).to include('<Conference')
      expect(TwilioVoiceCall.last.status).to eq('ringing')
    end

    it 'puts the caller in the queue when the stream ends with a transfer' do
      twilio_post(event_path('incoming'), params)
      call = TwilioVoiceCall.last
      call.update!(details: call.details.deep_merge('ai' => { 'state' => 'finished', 'outcome' => 'handoff' }))

      expect { twilio_post(event_path('ai_done', call), 'CallSid' => 'CA0100') }
        .to have_enqueued_job(ActionCableBroadcastJob).with(array_including(agent.pubsub_token), 'twilio_voice_call.ringing', anything)
      expect(response.body).to include('<Conference', call.conference_name)
      expect(call.reload.status).to eq('ringing')
    end

    it 'counts a call the AI ended as answered when the AI picked up' do
      twilio_post(event_path('incoming'), params)
      call = TwilioVoiceCall.last
      started_at = call.details.dig('ai', 'started_at')
      call.update!(details: call.details.deep_merge('ai' => { 'state' => 'finished', 'outcome' => 'ended' }))

      twilio_post(event_path('status', call), 'CallSid' => 'CA0100', 'CallStatus' => 'completed', 'CallDuration' => '80')

      expect(call.reload).to have_attributes(status: 'completed', agent_id: nil)
      expect(call.answered_at.to_i).to eq(started_at)
    end

    it 'gives a transfer nobody answered back to the AI to take a message, and logs it as a missed call', :aggregate_failures do
      account.update!(locale: 'pt_BR')
      twilio_post(event_path('incoming'), params)
      call = TwilioVoiceCall.last
      call.update!(details: call.details.deep_merge('ai' => { 'state' => 'finished', 'outcome' => 'handoff' }))
      twilio_post(event_path('ai_done', call), 'CallSid' => 'CA0100')
      redirect = stub_request(:post, "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls/CA0100.json")
                 .with { |request| URI.decode_www_form(request.body).to_h['Twiml'].to_s.include?('/media_stream') }
                 .to_return(status: 200, body: { sid: 'CA0100' }.to_json)

      travel(channel.ring_seconds + 2) { TwilioVoice::RingTimeoutJob.perform_now(call.id) }

      expect(redirect).to have_been_requested
      expect(call.reload).to have_attributes(status: 'in_progress', agent_id: nil)
      expect(call.details['ai']).to include('state' => 'answering', 'mode' => 'message', 'first' => hash_including('outcome' => 'handoff'))
      expect(TwilioVoice::Notifier.new(call).log_text).to include('anotando um recado')

      twilio_post(event_path('conference', call), 'StatusCallbackEvent' => 'conference-end', 'ConferenceSid' => 'CF1')
      expect(call.reload.status).to eq('in_progress')

      call.update!(details: call.details.deep_merge('ai' => { 'state' => 'finished', 'outcome' => 'ended', 'message_taken' => true }))
      twilio_post(event_path('ai_done', call), 'CallSid' => 'CA0100')
      expect(response.body).to include('<Hangup')

      twilio_post(event_path('status', call), 'CallSid' => 'CA0100', 'CallStatus' => 'completed', 'CallDuration' => '150')
      expect(call.reload).to have_attributes(status: 'missed', answered_at: nil)
      expect(TwilioVoice::Notifier.new(call).log_text).to include('recado anotado pela IA (Sofia)')
    end

    it 'keeps the unavailable message for a missed transfer when the inbox does not take messages' do
      channel.update!(ai_voice_settings: { take_message: false })
      twilio_post(event_path('incoming'), params)
      call = TwilioVoiceCall.last
      call.update!(details: call.details.deep_merge('ai' => { 'state' => 'finished', 'outcome' => 'handoff' }))
      twilio_post(event_path('ai_done', call), 'CallSid' => 'CA0100')
      redirect = stub_request(:post, "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls/CA0100.json")
                 .with { |request| URI.decode_www_form(request.body).to_h['Twiml'].to_s.include?('<Say') }
                 .to_return(status: 200, body: { sid: 'CA0100' }.to_json)

      travel(channel.ring_seconds + 2) { TwilioVoice::RingTimeoutJob.perform_now(call.id) }

      expect(redirect).to have_been_requested
      expect(call.reload.status).to eq('missed')
    end

    it 'refuses the media stream to a plain request and to an unknown inbox' do
      get "/twilio/voice/#{channel.webhook_token}/media_stream"
      expect(response).to have_http_status(:upgrade_required)

      get '/twilio/voice/unknown-token/media_stream',
          headers: { 'Upgrade' => 'websocket', 'Connection' => 'Upgrade', 'Sec-WebSocket-Key' => 'dGhlIHNhbXBsZSBub25jZQ==',
                     'Sec-WebSocket-Version' => '13' }
      expect(response).to have_http_status(:not_found)
    end
  end
end
