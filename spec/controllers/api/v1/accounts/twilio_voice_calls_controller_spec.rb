require 'rails_helper'

# Twilio REST calls are stubbed with WebMock: no real call, number or recording at Twilio.
RSpec.describe 'Twilio voice calls API', type: :request do
  include_context 'with Twilio voice encryption'

  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) { create(:channel_twilio_voice, account: account, phone_number: '+551140001000') }
  let(:inbox) { channel.inbox }
  let(:base_url) { "/api/v1/accounts/#{account.id}/twilio_voice_calls" }
  let(:twilio_calls_url) { "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Calls" }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:inbox_member, inbox: inbox, user: other_agent)
  end

  describe 'GET origins' do
    it 'lists the voice inboxes the agent can call from' do
      create(:channel_twilio_voice, account: account)

      get "#{base_url}/origins", headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body['available']).to be(true)
      expect(response.parsed_body['payload']).to eq([{ 'id' => inbox.id, 'name' => inbox.name, 'phone_number' => '+551140001000' }])
    end

    it 'lists every voice inbox for administrators' do
      create(:channel_twilio_voice, account: account)

      get "#{base_url}/origins", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body['payload'].size).to eq(2)
    end
  end

  describe 'GET preflight' do
    it 'accepts a valid number' do
      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '+55 11 98765-4321' }, headers: agent.create_new_auth_token

      expect(response.parsed_body).to include('blocked_reason' => nil, 'number' => '+5511987654321')
    end

    it 'explains why the call is blocked' do
      create(:contact, account: account, phone_number: '+5511987654321', blocked: true)
      headers = agent.create_new_auth_token

      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '123' }, headers: headers
      expect(response.parsed_body['blocked_reason']).to eq('invalid_number')

      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '+5511987654321' }, headers: headers
      expect(response.parsed_body['blocked_reason']).to eq('contact_blocked')

      ContactBlacklist.add!(create(:contact, account: account, phone_number: '+5511955554444'))
      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '+5511955554444' }, headers: headers
      expect(response.parsed_body['blocked_reason']).to eq('contact_blacklisted')

      CrmSendSetting.create!(account: account, paused: true)
      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '+5511900000000' }, headers: headers
      expect(response.parsed_body['blocked_reason']).to eq('account_paused')
    end

    it 'hides inboxes of other agents' do
      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '+5511987654321' }, headers: outsider.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end
  end

  # Discador: a Brazilian number typed without the country code is called with +55.
  describe 'GET preflight with a number typed without +55' do
    def preflight_number(to, inbox_id: inbox.id)
      get "#{base_url}/preflight", params: { inbox_id: inbox_id, to: to }, headers: agent.create_new_auth_token
      response.parsed_body['number']
    end

    it 'adds +55 to a mobile or landline number with a valid area code' do
      expect(preflight_number('+21999598465')).to eq('+5521999598465')
      expect(preflight_number('(21) 3333-4444')).to eq('+552133334444')
      expect(preflight_number('+5521999598465')).to eq('+5521999598465')
    end

    it 'keeps international numbers and numbers that are not Brazilian' do
      expect(preflight_number('+14155550123')).to eq('+14155550123')
      expect(preflight_number('+447911123456')).to eq('+447911123456')
      expect(preflight_number('+20999598465')).to eq('+20999598465')
    end

    it 'adds nothing on an inbox outside Brazil' do
      us_channel = create(:channel_twilio_voice, account: account, phone_number: '+14155550000')
      create(:inbox_member, inbox: us_channel.inbox, user: agent)

      expect(preflight_number('+21999598465', inbox_id: us_channel.inbox.id)).to eq('+21999598465')
    end
  end

  # A call the browser lost before it reached Twilio, or whose final callback did not arrive,
  # must not block the agent forever. A real call keeps blocking.
  describe 'an outbound call left behind' do
    let(:headers) { agent.create_new_auth_token }

    def left_call(**attributes)
      create(:twilio_voice_call, inbox: inbox, direction: 'outbound', agent: agent, to_number: '+5511911110000', **attributes)
    end

    def preflight_live_call
      get "#{base_url}/preflight", params: { inbox_id: inbox.id, to: '+5511911112222' }, headers: headers
      response.parsed_body['live_call']
    end

    it 'frees the agent from a call that never reached Twilio' do
      call = left_call(status: 'dialing', provider_call_id: "pending-#{SecureRandom.uuid}", created_at: 2.minutes.ago)

      expect(preflight_live_call).to be_nil
      expect(call.reload).to have_attributes(status: 'failed', ended_at: be_present)

      post base_url, params: { inbox_id: inbox.id, to: '+5511911112222' }, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
    end

    it 'still blocks while a new call is reaching Twilio' do
      call = left_call(status: 'dialing', provider_call_id: "pending-#{SecureRandom.uuid}", created_at: 5.seconds.ago)

      expect(preflight_live_call).to include('id' => call.id)
      expect(call.reload.status).to eq('dialing')
    end

    it 'closes a call that Twilio already ended' do
      call = left_call(status: 'in_progress', provider_call_id: 'CAended', answered_at: 1.minute.ago)
      stub_request(:get, "#{twilio_calls_url}/CAended.json").to_return(status: 200, body: { sid: 'CAended', status: 'completed' }.to_json)

      expect(preflight_live_call).to be_nil
      expect(call.reload).to have_attributes(status: 'completed', twilio_status: 'completed')
    end

    it 'keeps blocking on a call still going on at Twilio' do
      call = left_call(status: 'in_progress', provider_call_id: 'CAup', answered_at: 1.minute.ago)
      stub_request(:get, "#{twilio_calls_url}/CAup.json").to_return(status: 200, body: { sid: 'CAup', status: 'in-progress' }.to_json)

      expect(preflight_live_call).to include('id' => call.id)
      expect(call.reload.status).to eq('in_progress')
    end

    it 'keeps blocking when Twilio cannot be checked' do
      call = left_call(status: 'dialing', provider_call_id: 'CAunknown', created_at: 2.minutes.ago)
      stub_request(:get, "#{twilio_calls_url}/CAunknown.json").to_return(status: 500, body: { message: 'down' }.to_json)

      expect(preflight_live_call).to include('id' => call.id)

      post base_url, params: { inbox_id: inbox.id, to: '+5511911112222' }, headers: headers, as: :json
      expect(response.parsed_body['error']).to eq('call_in_progress')
      expect(call.reload.status).to eq('dialing')
    end

    it 'keeps blocking when Twilio times out' do
      call = left_call(status: 'in_progress', provider_call_id: 'CAslow', answered_at: 1.minute.ago)
      stub_request(:get, "#{twilio_calls_url}/CAslow.json").to_timeout

      expect(preflight_live_call).to include('id' => call.id)
      expect(call.reload.status).to eq('in_progress')
    end
  end

  # Settings > Roles: the calls follow the conversations the person opens.
  describe 'an agent whose role opens only their own conversations' do
    let(:contact) { create(:contact, account: account, phone_number: '+5511987654321') }
    let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: contact, source_id: contact.phone_number) }
    let(:conversation) do
      create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox, assignee: other_agent)
    end
    let!(:call) { create(:twilio_voice_call, account: account, inbox: inbox, contact: contact, conversation: conversation) }

    before do
      role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage call_make call_recording])
      agent.account_users.find_by(account: account).update!(custom_role: role)
    end

    it 'hides the calls of a colleague' do
      headers = agent.create_new_auth_token

      get base_url, headers: headers
      expect(response.parsed_body['payload']).to be_empty

      { get: call.id, post: "#{call.id}/accept" }.each do |verb, path|
        public_send(verb, "#{base_url}/#{path}", headers: headers)
        expect(response).to have_http_status(:not_found)
      end
      get "#{base_url}/#{call.id}/recording", headers: headers
      expect(response).to have_http_status(:not_found)
      get "#{base_url}/preflight", params: { inbox_id: inbox.id, conversation_id: conversation.display_id }, headers: headers
      expect(response).to have_http_status(:not_found)
      expect(call.reload).to be_ringing
    end

    it 'does not call a number inside the conversation of a colleague' do
      inbox.update!(lock_to_single_conversation: true)
      call.update!(status: 'completed')

      expect { post base_url, params: { inbox_id: inbox.id, to: '+5511987654321' }, headers: agent.create_new_auth_token, as: :json }
        .not_to change(TwilioVoiceCall, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('conversation_restricted')
    end

    it 'shows the call when they take part in the conversation' do
      conversation.conversation_participants.create!(user: agent)

      get base_url, headers: agent.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to eq([call.id])
    end
  end

  describe 'POST create' do
    it 'starts an outbound call from a conversation of another inbox and logs it in the voice inbox' do
      contact = create(:contact, account: account, name: 'Maria', phone_number: '+5511987654321')
      other_inbox = create(:inbox, account: account)
      create(:inbox_member, inbox: other_inbox, user: agent)
      conversation = create(:conversation, account: account, inbox: other_inbox, contact: contact)

      post base_url, params: { inbox_id: inbox.id, conversation_id: conversation.display_id },
                     headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      call = TwilioVoiceCall.find(response.parsed_body['id'])
      expect(call).to have_attributes(direction: 'outbound', status: 'dialing', agent_id: agent.id, contact_id: contact.id,
                                      to_number: '+5511987654321', from_number: '+551140001000')
      expect(call.conversation.inbox).to eq(inbox)
      expect(response.parsed_body['token']).to be_present
      expect(response.parsed_body['identity']).to eq("cw_#{account.id}_#{agent.id}")
    end

    it 'calls a typed number (Discador) and creates its contact' do
      post base_url, params: { inbox_id: inbox.id, to: '+5511911112222' }, headers: agent.create_new_auth_token, as: :json

      call = TwilioVoiceCall.last
      expect(call.contact.phone_number).to eq('+5511911112222')
      expect(call.message.content).to include('+5511911112222')
    end

    it 'refuses a second live call of the same agent' do
      post base_url, params: { inbox_id: inbox.id, to: '+5511911112222' }, headers: agent.create_new_auth_token, as: :json
      post base_url, params: { inbox_id: inbox.id, to: '+5511911113333' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('call_in_progress')
    end

    it 'does not open conversations the agent cannot see' do
      conversation = create(:conversation, account: account, inbox: create(:inbox, account: account))

      post base_url, params: { inbox_id: inbox.id, conversation_id: conversation.display_id },
                     headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'POST accept' do
    let!(:call) { create(:twilio_voice_call, inbox: inbox) }

    it 'gives the call to the first agent and 409 to the others' do
      post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['token']).to be_present
      expect(call.reload).to have_attributes(status: 'accepting', agent_id: agent.id)

      post "#{base_url}/#{call.id}/accept", headers: other_agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
      expect(call.reload.agent_id).to eq(agent.id)
    end

    it 'shows the ringing call to an agent or administrator of any status, who can answer it' do
      { agent => :busy, other_agent => :offline, admin => :offline }.each do |user, availability|
        user.account_users.first.update!(availability: availability)
        ringing = create(:twilio_voice_call, inbox: inbox)
        headers = user.create_new_auth_token

        get base_url, params: { ringing: 1 }, headers: headers
        expect(response.parsed_body['payload'].pluck('id')).to include(ringing.id)

        post "#{base_url}/#{ringing.id}/accept", headers: headers, as: :json
        expect(response.parsed_body['token']).to be_present
        expect(ringing.reload.agent_id).to eq(user.id)
      end
    end

    it 'stops ringing for the others once someone answers' do
      expect { post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json }
        .to have_enqueued_job(ActionCableBroadcastJob)
        .with(array_including(other_agent.pubsub_token), 'twilio_voice_call.updated', hash_including(status: 'accepting', agent_id: agent.id))

      get base_url, params: { ringing: 1 }, headers: other_agent.create_new_auth_token
      expect(response.parsed_body['payload']).to eq([])
    end

    it 'is not available outside the inbox' do
      post "#{base_url}/#{call.id}/accept", headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'is only for the people a key of the menu rings' do
      call.update!(details: { 'menu' => { 'state' => 'routed', 'ring_user_ids' => [other_agent.id] } })

      post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)

      post "#{base_url}/#{call.id}/accept", headers: other_agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'GET index' do
    it 'lists the calls of the agent inboxes and the ones still ringing' do
      ringing = create(:twilio_voice_call, inbox: inbox)
      done = create(:twilio_voice_call, inbox: inbox, status: 'completed')
      create(:twilio_voice_call)

      get base_url, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body['payload'].pluck('id')).to eq([done.id, ringing.id])

      get base_url, params: { ringing: 1 }, headers: agent.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([ringing.id])
    end

    it 'shows a call a key of the menu rings for a team or a person only to them' do
      only_other = create(:twilio_voice_call, inbox: inbox, details: { 'menu' => { 'ring_user_ids' => [other_agent.id] } })
      everyone = create(:twilio_voice_call, inbox: inbox, details: { 'menu' => { 'ring_user_ids' => nil } })

      get base_url, params: { ringing: 1 }, headers: agent.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([everyone.id])

      get base_url, params: { ringing: 1 }, headers: other_agent.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([everyone.id, only_other.id])
    end
  end

  describe 'POST hangup' do
    it 'ends the call at Twilio for the call agent' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'in_progress', agent: agent, answered_at: 1.minute.ago,
                                        provider_call_id: 'CAcustomer')
      hangup = stub_request(:post, "#{twilio_calls_url}/CAcustomer.json")
               .with(body: { 'Status' => 'completed' })
               .to_return(status: 200, body: { sid: 'CAcustomer', status: 'completed' }.to_json)

      post "#{base_url}/#{call.id}/hangup", headers: agent.create_new_auth_token, as: :json

      expect(hangup).to have_been_requested
      expect(call.reload).to have_attributes(status: 'completed', duration_seconds: be_within(2).of(60))
    end

    it 'does not let another agent end the call' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'in_progress', agent: agent)

      post "#{base_url}/#{call.id}/hangup", headers: other_agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'transfer' do
    let(:call) do
      create(:twilio_voice_call, inbox: inbox, status: 'in_progress', agent: agent, answered_at: 1.minute.ago, provider_call_id: 'CAcustomer')
    end
    let(:target_params) { { params: { agent_id: other_agent.id }, headers: agent.create_new_auth_token, as: :json } }

    before do
      allow(OnlineStatusTracker).to receive(:get_available_users).and_return(other_agent.id.to_s => 'online')
      stub_request(:post, "#{twilio_calls_url}/CAcustomer.json").to_return(status: 200, body: { sid: 'CAcustomer' }.to_json)
    end

    it 'passes the call to another agent of the inbox' do
      get "#{base_url}/#{call.id}/transfer_targets", headers: agent.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([other_agent.id])

      post "#{base_url}/#{call.id}/transfer", **target_params
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['transfer']).to include('state' => 'ringing', 'to_agent_id' => other_agent.id)
    end

    it 'shows up for the chosen agent after a page reload, and only they can answer' do
      post "#{base_url}/#{call.id}/transfer", **target_params

      get base_url, params: { ringing: 1 }, headers: agent.create_new_auth_token
      expect(response.parsed_body['payload']).to eq([])
      get base_url, params: { ringing: 1 }, headers: other_agent.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([call.id])

      post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
      post "#{base_url}/#{call.id}/accept", headers: other_agent.create_new_auth_token, as: :json
      expect(response.parsed_body['token']).to be_present
      expect(response.parsed_body['transfer']['state']).to eq('accepting')
    end

    it 'is refused for a call of another agent, outside the inbox, or an agent who is not online' do
      post "#{base_url}/#{call.id}/transfer", **target_params, headers: other_agent.create_new_auth_token
      expect([response.status, response.parsed_body['error']]).to eq([422, 'not_transferable'])

      post "#{base_url}/#{call.id}/transfer", **target_params, headers: outsider.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      allow(OnlineStatusTracker).to receive(:get_available_users).and_return({})
      post "#{base_url}/#{call.id}/transfer", **target_params
      expect([response.status, response.parsed_body['error']]).to eq([422, 'agent_unavailable'])
    end

    it 'goes back when the chosen agent declines, and nobody else can decline it' do
      post "#{base_url}/#{call.id}/transfer", **target_params
      post "#{base_url}/#{call.id}/decline_transfer", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)

      post "#{base_url}/#{call.id}/decline_transfer", headers: other_agent.create_new_auth_token, as: :json
      expect(response.parsed_body['transfer']).to include('to_agent_id' => agent.id, 'returned' => true, 'declined' => true)
      expect(TwilioVoice::Notifier.new(call.reload).log_text).to include('declined the transfer')
    end

    it 'does not say the agent declined when their browser could not connect' do
      post "#{base_url}/#{call.id}/transfer", **target_params
      post "#{base_url}/#{call.id}/decline_transfer", params: { unable: true }, headers: other_agent.create_new_auth_token, as: :json
      expect(response.parsed_body['transfer']).to include('returned' => true, 'declined' => false)
      expect(TwilioVoice::Notifier.new(call.reload).log_text).to include('did not take the transfer')
    end
  end

  describe 'GET recording' do
    it 'streams the MP3 from Twilio with the inbox API key' do
      sid = "RE#{SecureRandom.hex(16)}"
      call = create(:twilio_voice_call, inbox: inbox, status: 'completed', recording_sid: sid)
      stub_request(:get, "https://api.twilio.com/2010-04-01/Accounts/#{channel.account_sid}/Recordings/#{sid}.mp3")
        .with(basic_auth: [channel.api_key_sid, channel.api_key_secret])
        .to_return(status: 200, body: 'ID3-fake-mp3')

      get "#{base_url}/#{call.id}/recording", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq('ID3-fake-mp3')
      expect(response.headers['Cache-Control']).to include('private')
    end

    it 'returns 404 without a recording' do
      call = create(:twilio_voice_call, inbox: inbox, status: 'completed')

      get "#{base_url}/#{call.id}/recording", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    describe 'of our copy' do
      let(:sids) { Array.new(2) { "RE#{SecureRandom.hex(16)}" } }
      let(:call) do
        create(:twilio_voice_call, inbox: inbox, status: 'completed', recording_sid: sids.first, details: { 'recording_sids' => sids },
                                   created_at: Time.utc(2026, 12, 28, 15))
      end

      before do
        sids.each_with_index { |sid, i| call.recordings.attach(io: StringIO.new("parte #{i + 1}"), filename: "#{sid}.mp3", identify: false) }
      end

      def get_recording(user, **params)
        get "#{base_url}/#{call.id}/recording", params: params, headers: user.create_new_auth_token
        response
      end

      it 'downloads every part for an administrator, with the number and the day in the name', :aggregate_failures do
        bodies = [0, 1].map { |part| get_recording(admin, part: part, download: 1).body }

        expect(bodies).to eq(['parte 1', 'parte 2'])
        expect(response.headers['Content-Disposition']).to start_with('attachment')
        expect(response.headers['Content-Disposition']).to include("call-#{call.display_id}-2026-12-28-part-2.mp3")
        expect(response.headers['Cache-Control']).to include('no-store')
      end

      it 'lets an agent listen, not download', :aggregate_failures do
        expect(get_recording(agent, download: 1)).to have_http_status(:unauthorized)
        expect(response.body).not_to include('parte 1')

        expect(get_recording(agent)).to have_http_status(:ok)
        expect(response.body).to eq('parte 1')
        expect(response.headers['Content-Disposition']).to start_with('inline')
      end

      it 'is closed for an agent without the permission and for another account', :aggregate_failures do
        stranger = create(:user, account: create(:account), role: :administrator)
        role = create(:custom_role, account: account, permissions: %w[conversation_manage call_view])
        agent.account_users.find_by(account: account).update!(custom_role: role)

        [agent, stranger].product([{}, { download: 1 }]).each do |user, params|
          expect(get_recording(user, **params)).to have_http_status(:unauthorized)
        end
      end
    end
  end

  describe 'creating the inbox' do
    let(:channel_params) do
      { type: 'twilio_voice', phone_number: '+551140002000', account_sid: "AC#{SecureRandom.hex(16)}", auth_token: 'secret-auth',
        api_key_sid: "SK#{SecureRandom.hex(16)}", api_key_secret: 'secret-key', twiml_app_sid: "AP#{SecureRandom.hex(16)}",
        recording_enabled: true }
    end

    it 'creates a voice inbox and never returns its secrets' do
      post "/api/v1/accounts/#{account.id}/inboxes", params: { name: 'Ligações RJ', channel: channel_params },
                                                     headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['channel_type']).to eq('Channel::TwilioVoice')
      expect(body['twilio_voice_webhook_urls']['number_voice_url']).to include('/twilio/voice/')
      expect(response.body).not_to include('secret-auth', 'secret-key')
    end

    it 'is refused while the server has no encryption keys' do
      allow(Channel::TwilioVoice).to receive(:encryption_ready?).and_return(false)

      expect do
        post "/api/v1/accounts/#{account.id}/inboxes", params: { name: 'Ligações RJ', channel: channel_params },
                                                       headers: admin.create_new_auth_token, as: :json
      end.not_to change(Channel::TwilioVoice, :count)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq('encryption_unavailable')
    end
  end
end
