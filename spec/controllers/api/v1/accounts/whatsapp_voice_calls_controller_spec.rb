require 'rails_helper'

RSpec.describe 'WhatsApp voice calls API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true))
    end
  end
  let(:inbox_token) { channel.provider_config['api_key'] }
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, name: 'Maria Cliente') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact) }
  let!(:call) do
    WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: contact, conversation: conversation,
                              provider_call_id: 'wacid.ABC', sdp_offer: 'v=0 offer')
  end
  let(:meta_url) { "https://graph.facebook.com/v23.0/#{channel.provider_config['phone_number_id']}/calls" }
  let(:base_url) { "/api/v1/accounts/#{account.id}/whatsapp_voice_calls" }

  def stub_meta(action, status: 200, body: { success: true })
    stub_request(:post, meta_url)
      .with(body: hash_including('messaging_product' => 'whatsapp', 'call_id' => 'wacid.ABC', 'action' => action),
            headers: { 'Authorization' => "Bearer #{inbox_token}" })
      .to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:inbox_member, inbox: inbox, user: other_agent)
  end

  # Settings > Roles: the calls follow the conversations the person opens.
  describe 'an agent whose role opens only their own conversations' do
    before do
      conversation.update!(assignee: other_agent)
      role = create(:custom_role, account: account, permissions: %w[conversation_participating_manage call_make])
      agent.account_users.find_by(account: account).update!(custom_role: role)
    end

    it 'does not see, answer or call in the conversation of a colleague' do
      headers = agent.create_new_auth_token

      get base_url, headers: headers
      expect(response.parsed_body['payload']).to be_empty
      get "#{base_url}/#{call.id}", headers: headers
      expect(response).to have_http_status(:not_found)
      post "#{base_url}/#{call.id}/pre_accept", params: { sdp_answer: 'v=0 answer' }, headers: headers, as: :json
      expect(response).to have_http_status(:not_found)
      expect(call.reload).to be_ringing

      post base_url, params: { conversation_id: conversation.display_id, sdp_offer: 'v=0 offer' }, headers: headers, as: :json
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['error']).to eq('not_inbox_member')
    end
  end

  describe 'GET index' do
    it 'lists ringing calls of the agent inboxes without the SDP' do
      get base_url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body['payload']
      expect(payload.pluck('id')).to eq([call.id])
      expect(payload.first).not_to have_key('sdp_offer')
      expect(payload.first['contact']['name']).to eq('Maria Cliente')
    end

    it 'lists the ringing calls for an administrator outside the inbox' do
      get base_url, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['payload'].pluck('id')).to eq([call.id])
    end

    it 'hides calls of inboxes the agent is not a member of' do
      get base_url, headers: outsider.create_new_auth_token, as: :json
      expect(response.parsed_body['payload']).to eq([])
    end

    it 'requires authentication' do
      get base_url, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET show' do
    it 'returns the SDP offer while ringing' do
      get "#{base_url}/#{call.id}", headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body['sdp_offer']).to eq('v=0 offer')
    end

    it 'never exposes the inbox token' do
      get "#{base_url}/#{call.id}", headers: agent.create_new_auth_token, as: :json
      expect(response.body).not_to include(inbox_token)
    end

    it 'blocks agents outside the inbox' do
      get "#{base_url}/#{call.id}", headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST pre_accept' do
    it 'claims the call and sends the SDP answer to Meta' do
      request_stub = stub_meta('pre_accept')

      post "#{base_url}/#{call.id}/pre_accept", params: { sdp_answer: 'v=0 answer' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(request_stub).to have_been_requested
      expect(call.reload).to be_accepting
      expect(call.agent).to eq(agent)
      expect(call.sdp_answer).to eq('v=0 answer')
    end

    it 'returns 409 when another agent already took the call' do
      call.update!(status: 'accepting', agent: other_agent)

      post "#{base_url}/#{call.id}/pre_accept", params: { sdp_answer: 'v=0 answer' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:conflict)
      expect(response.parsed_body['payload']['agent_id']).to eq(other_agent.id)
    end

    it 'gives the call to the first agent who answers and stops ringing for the others', :aggregate_failures do
      request_stub = stub_meta('pre_accept')
      url = "#{base_url}/#{call.id}/pre_accept"

      expect do
        post url, params: { sdp_answer: 'v=0 first' }, headers: agent.create_new_auth_token, as: :json
      end.to have_enqueued_job(ActionCableBroadcastJob)
        .with(array_including(agent.pubsub_token, other_agent.pubsub_token), 'whatsapp_voice_call.updated',
              hash_including(status: 'accepting', agent_id: agent.id))
      expect(response).to have_http_status(:ok)

      post url, params: { sdp_answer: 'v=0 second' }, headers: other_agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
      expect(request_stub).to have_been_requested.once
      expect(call.reload).to have_attributes(status: 'accepting', agent: agent, sdp_answer: 'v=0 first')
    end

    it 'checks the call again under the lock when two agents click at the same time', :aggregate_failures do
      claimed = false
      allow(Conversations::RoleScope).to receive(:new).and_wrap_original do |original, *args|
        original.call(*args).tap do |scope|
          allow(scope).to receive(:apply_to_calls).and_wrap_original do |apply, calls|
            # The colleague takes the call after this request read it as ringing.
            loaded = apply.call(calls).load
            claimed = call.update!(status: 'accepting', agent: other_agent)
            loaded
          end
        end
      end

      post "#{base_url}/#{call.id}/pre_accept", params: { sdp_answer: 'v=0 late' }, headers: agent.create_new_auth_token, as: :json

      expect(claimed).to be(true)
      expect(response).to have_http_status(:conflict)
      expect(call.reload.agent).to eq(other_agent)
    end

    it 'releases the call when Meta refuses' do
      stub_meta('pre_accept', status: 400, body: { error: { message: 'Calling not enabled', code: 138_000 } })

      post "#{base_url}/#{call.id}/pre_accept", params: { sdp_answer: 'v=0 answer' }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => I18n.t('whatsapp_voice_calls.meta_errors.code_138000', locale: :en),
                                              'code' => 138_000)
      expect(call.reload).to be_ringing
      expect(call.agent).to be_nil
    end
  end

  describe 'POST accept' do
    before { call.update!(status: 'accepting', agent: agent, sdp_answer: 'v=0 answer') }

    it 'accepts with the same SDP answer and starts the call' do
      request_stub = stub_meta('accept').with(body: hash_including('session' => { 'sdp_type' => 'answer', 'sdp' => 'v=0 answer' },
                                                                   'biz_opaque_callback_data' => "chatwoot-call-#{call.id}"))

      post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(request_stub).to have_been_requested
      expect(call.reload).to be_in_progress
      expect(call.answered_at).to be_present
      expect(call.sdp_offer).to be_nil
    end

    it 'keeps in the call what was asked for at that moment', :aggregate_failures do
      stub_meta('accept')
      channel.provider_config.merge!('record_voice_calls' => true, 'transcribe_voice_calls' => false)
      channel.save!(validate: false)

      post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json
      channel.provider_config.merge!('record_voice_calls' => false, 'transcribe_voice_calls' => true)
      channel.save!(validate: false)

      expect(call.reload.captures_requested).to eq(['recording'])
    end

    it 'only lets the agent who pre-accepted finish the accept' do
      post "#{base_url}/#{call.id}/accept", headers: other_agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
    end

    it 'marks the call as failed when Meta refuses' do
      stub_meta('accept', status: 400, body: { error: { message: 'Connection timeout', code: 138_007 } })

      post "#{base_url}/#{call.id}/accept", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(call.reload).to be_failed
      expect(call.error_code).to eq(138_007)
    end
  end

  describe 'POST reject' do
    it 'rejects a ringing call' do
      request_stub = stub_meta('reject')

      expect do
        post "#{base_url}/#{call.id}/reject", headers: agent.create_new_auth_token, as: :json
      end.to have_enqueued_job(ActionCableBroadcastJob).with(anything, 'whatsapp_voice_call.updated', anything)

      expect(request_stub).to have_been_requested
      expect(call.reload).to be_rejected
      expect(call.agent).to eq(agent)
      expect(call.message.content).to include(agent.available_name)
    end

    it 'cannot reject a call already answered' do
      call.update!(status: 'in_progress', agent: other_agent, answered_at: Time.zone.now)
      post "#{base_url}/#{call.id}/reject", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
    end
  end

  describe 'POST terminate' do
    before { call.update!(status: 'in_progress', agent: agent, answered_at: 135.seconds.ago) }

    it 'ends the call and records the duration' do
      request_stub = stub_meta('terminate')

      post "#{base_url}/#{call.id}/terminate", headers: agent.create_new_auth_token, as: :json

      expect(request_stub).to have_been_requested
      expect(call.reload).to be_completed
      expect(call.duration_seconds).to be_within(2).of(135)
    end

    it 'closes the call even if Meta already ended it' do
      stub_meta('terminate', status: 400, body: { error: { message: 'Call not found', code: 138_006 } })

      post "#{base_url}/#{call.id}/terminate", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(call.reload).to be_completed
    end

    it 'does not let another agent hang up' do
      post "#{base_url}/#{call.id}/terminate", headers: other_agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
    end

    it 'lets an administrator hang up' do
      stub_meta('terminate')
      create(:inbox_member, inbox: inbox, user: admin)

      post "#{base_url}/#{call.id}/terminate", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(call.reload).to be_completed
    end
  end

  describe 'recording and transcript of a call' do
    let(:document) { { transcript: { language: 'pt', segments: [{ speaker: 'Customer', start: 2, text: '<img src=x>' }] } }.to_json }

    before do
      call.update!(status: 'completed', details: { 'recording' => { 'media_id' => '111', 'status' => 'ready' },
                                                   'transcript' => { 'media_id' => '222', 'status' => 'ready' } })
      call.recording.attach(io: StringIO.new('OggS'), filename: 'call.ogg', content_type: 'audio/ogg', identify: false)
      call.transcript.attach(io: StringIO.new(document), filename: 'call.json', content_type: 'application/json', identify: false)
    end

    it 'sends the audio through Chatwoot, without any link of Meta', :aggregate_failures do
      get "#{base_url}/#{call.id}/recording", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.body).to eq('OggS')
      expect(response.media_type).to eq('audio/ogg')
      expect(response.headers['Cache-Control']).to include('no-store')
    end

    it 'downloads the audio only for an administrator', :aggregate_failures do
      get "#{base_url}/#{call.id}/recording", params: { download: 1 }, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
      expect(response.body).not_to include('OggS')

      get "#{base_url}/#{call.id}/recording", params: { download: 1 }, headers: admin.create_new_auth_token
      expect(response.body).to eq('OggS')
      expect(response.headers['Content-Disposition']).to start_with('attachment')
      expect(response.headers['Content-Disposition']).to include("call-#{call.display_id}-#{call.created_at.to_date.iso8601}.ogg")
    end

    it 'sends who spoke, when and what' do
      get "#{base_url}/#{call.id}/transcript", headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('language' => 'pt', 'segments' => [{ 'start' => 2.0, 'speaker' => 'contact', 'text' => '<img src=x>' }])
    end

    it 'is only for who can see the conversation', :aggregate_failures do
      stranger = create(:user, account: create(:account), role: :administrator)
      %w[recording transcript].each do |kind|
        get "#{base_url}/#{call.id}/#{kind}", headers: outsider.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unauthorized)
        get "#{base_url}/#{call.id}/#{kind}", headers: stranger.create_new_auth_token, as: :json
        expect(response).to have_http_status(:unauthorized)
        get "#{base_url}/#{call.id}/#{kind}", as: :json
        expect(response).to have_http_status(:unauthorized)
        get "#{base_url}/#{call.id}/#{kind}", headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:ok)
      end
    end

    it 'answers 404 while the file is not here', :aggregate_failures do
      call.update!(details: call.details.deep_merge('recording' => { 'status' => 'pending' }))
      get "#{base_url}/#{call.id}/recording", headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      call.update!(conversation: nil)
      get "#{base_url}/#{call.id}/transcript", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end
end
