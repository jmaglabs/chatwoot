require 'rails_helper'

RSpec.describe 'WhatsApp outbound calls API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_agent) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true, 'make_voice_calls' => true))
    end
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:phone_id) { channel.provider_config['phone_number_id'] }
  let(:calls_url) { "https://graph.facebook.com/v23.0/#{phone_id}/calls" }
  let(:base_url) { "/api/v1/accounts/#{account.id}/whatsapp_voice_calls" }
  let(:sdp_offer) { "v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n" }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:inbox_member, inbox: inbox, user: other_agent)
  end

  describe 'GET outbound_status' do
    it 'returns the permission of the customer' do
      stub_request(:get, "https://graph.facebook.com/v23.0/#{phone_id}/call_permissions")
        .with(query: { 'user_wa_id' => '5511999990000' })
        .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                   body: { permission: { status: 'permanent' },
                           actions: [{ action_name: 'start_call', can_perform_action: true, limits: [] }] }.to_json)

      get "#{base_url}/outbound_status", params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('blocked_reason' => nil, 'can_start_call' => true)
      expect(response.parsed_body['permission']).to include('status' => 'permanent')
      expect(response.body).not_to include(channel.provider_config['api_key'])
    end

    it 'returns 403 without conversation data to agents outside the inbox' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing,
                       content_attributes: { 'whatsapp_call_permission' => { 'type' => 'request', 'state' => 'pending' } })
      WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: contact, conversation: conversation, agent: agent,
                                direction: 'outbound', status: 'dialing', provider_call_id: 'wacid.LIVE')

      get "#{base_url}/outbound_status", params: { conversation_id: conversation.display_id }, headers: outsider.create_new_auth_token

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq('error' => 'not_inbox_member')
      expect(response.body).not_to include(contact.name)
      expect(response.body).not_to include('wacid.LIVE')
    end

    it 'returns 403 to outsiders even when calls are disabled in the inbox' do
      channel.update!(provider_config: channel.provider_config.merge('make_voice_calls' => false))
      get "#{base_url}/outbound_status", params: { conversation_id: conversation.display_id }, headers: outsider.create_new_auth_token
      expect(response).to have_http_status(:forbidden)
    end

    it 'lets account admins outside the inbox see the panel' do
      admin = create(:user, account: account, role: :administrator)
      stub_request(:get, /call_permissions/).to_return(status: 200, body: { permission: { status: 'no_permission' }, actions: [] }.to_json,
                                                       headers: { 'Content-Type' => 'application/json' })
      get "#{base_url}/outbound_status", params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:ok)
    end
  end

  describe 'POST request_permission' do
    it 'creates the request message in the conversation' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)
      stub_request(:get, /call_permissions/).to_return(status: 200, body: { permission: { status: 'no_permission' }, actions: [] }.to_json,
                                                       headers: { 'Content-Type' => 'application/json' })

      post "#{base_url}/request_permission", params: { conversation_id: conversation.display_id, body: 'Posso te ligar?' },
                                             headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      message = conversation.messages.find(response.parsed_body['message_id'])
      expect(message.content).to eq('Posso te ligar?')
      expect(response.parsed_body.dig('status', 'request', 'state')).to eq('pending')
    end

    it 'waits for a person to take a new conversation when they are born pending' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)
      conversation.update!(assignee: nil, status: :pending)
      account.update!(new_conversations_pending: true)
      stub_request(:get, /call_permissions/).to_return(status: 200, body: { permission: { status: 'no_permission' }, actions: [] }.to_json,
                                                       headers: { 'Content-Type' => 'application/json' })
      params = { conversation_id: conversation.display_id, body: 'Posso te ligar?' }
      headers = agent.create_new_auth_token

      expect { post "#{base_url}/request_permission", params: params, headers: headers, as: :json }.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq('reason' => 'pending', 'error' => I18n.t('conversations.reply_rule.pending'))

      post "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/assignments",
           params: { assignee_id: agent.id }, headers: headers, as: :json
      post "#{base_url}/request_permission", params: params, headers: headers, as: :json
      expect(response).to have_http_status(:ok)
    end

    it 'forbids agents outside the inbox without creating a message' do
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)
      expect do
        post "#{base_url}/request_permission", params: { conversation_id: conversation.display_id },
                                               headers: outsider.create_new_auth_token, as: :json
      end.not_to change(Message, :count)
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq('error' => 'not_inbox_member')
    end

    it 'refuses outside the 24h window' do
      post "#{base_url}/request_permission", params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('outside_messaging_window')
    end
  end

  describe 'POST create' do
    it 'starts the call with the browser offer' do
      stub_request(:post, calls_url).with(body: hash_including('action' => 'connect', 'to' => '5511999990000'))
                                    .to_return(status: 200, body: { calls: [{ id: 'wacid.NEW' }] }.to_json,
                                               headers: { 'Content-Type' => 'application/json' })

      post base_url, params: { conversation_id: conversation.display_id, sdp_offer: sdp_offer }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('direction' => 'outbound', 'status' => 'dialing')
      expect(WhatsappVoiceCall.last).to have_attributes(provider_call_id: 'wacid.NEW', agent_id: agent.id)
    end

    it 'returns the Meta error code' do
      stub_request(:get, calls_url.sub(%r{/calls\z}, '/settings'))
        .to_return(status: 200, body: { calling: { status: 'ENABLED' } }.to_json, headers: { 'Content-Type' => 'application/json' })
      stub_request(:post, calls_url).to_return(status: 400, body: { error: { message: 'No permission', code: 138_006 } }.to_json,
                                               headers: { 'Content-Type' => 'application/json' })

      post base_url, params: { conversation_id: conversation.display_id, sdp_offer: sdp_offer }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['code']).to eq(138_006)
      expect(WhatsappVoiceCall.count).to eq(0)
    end

    it 'respects the emergency pause' do
      CrmSendSetting.create!(account: account, paused: true, paused_at: Time.current)
      post base_url, params: { conversation_id: conversation.display_id, sdp_offer: sdp_offer }, headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body['error']).to eq('account_paused')
    end

    it 'forbids agents outside the inbox' do
      post base_url, params: { conversation_id: conversation.display_id, sdp_offer: sdp_offer }, headers: outsider.create_new_auth_token, as: :json
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq('error' => 'not_inbox_member')
      expect(WhatsappVoiceCall.count).to eq(0)
    end
  end

  describe 'GET show of an outbound call' do
    let!(:call) do
      WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: contact, conversation: conversation, agent: agent,
                                direction: 'outbound', status: 'dialing', provider_call_id: 'wacid.NEW', sdp_answer: 'v=0 answer')
    end

    it 'gives the SDP answer only to the calling agent' do
      get "#{base_url}/#{call.id}", headers: agent.create_new_auth_token, as: :json
      expect(response.parsed_body['sdp_answer']).to eq('v=0 answer')

      get "#{base_url}/#{call.id}", headers: other_agent.create_new_auth_token, as: :json
      expect(response.parsed_body['sdp_answer']).to be_nil
    end

    it 'is not listed as a ringing call' do
      get base_url, headers: other_agent.create_new_auth_token, as: :json
      expect(response.parsed_body['payload']).to eq([])
    end

    it 'can be cancelled before the customer answers' do
      stub_request(:post, calls_url).with(body: hash_including('action' => 'terminate'))
                                    .to_return(status: 200, body: '{"success":true}', headers: { 'Content-Type' => 'application/json' })

      post "#{base_url}/#{call.id}/terminate", headers: agent.create_new_auth_token, as: :json

      expect(call.reload).to be_missed
      expect(call.sdp_answer).to be_nil
    end
  end
end
