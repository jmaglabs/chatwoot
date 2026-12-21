require 'rails_helper'

RSpec.describe 'Conversation video call API', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:user, account: account, role: :agent, name: 'Ana Atendente') }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/video_call" }

  before { create(:inbox_member, inbox: conversation.inbox, user: agent) }

  describe 'POST /video_call' do
    it 'opens the room and schedules its expiry' do
      expect do
        post path, headers: agent.create_new_auth_token, as: :json
      end.to change(ConversationVideoCall, :count).by(1).and have_enqueued_job(ConversationVideoCalls::ExpireJob)

      expect(response).to have_http_status(:ok)
      call = ConversationVideoCall.last
      expect(response.parsed_body['created']).to be(true)
      expect(response.parsed_body['payload']).to include('id' => call.id, 'status' => 'live', 'usable' => true, 'link_sent' => true,
                                                         'conversation_id' => conversation.display_id, 'link_minutes' => 30)
      expect(response.parsed_body['payload']['link']).to end_with("/video-call/#{call.token}")
      expect(response.parsed_body['payload']['ice_servers']).to be_present
      expect(call).to have_attributes(token: match(/\A[a-f0-9]{64}\z/), created_by: agent)
    end

    it 'logs the activity line and sends the link to the contact' do
      post path, headers: agent.create_new_auth_token, as: :json

      call = ConversationVideoCall.last
      messages = conversation.messages.reload
      expect(messages.activity.last.content).to eq("Video call started by #{agent.available_name}")
      expect(messages.outgoing.last).to have_attributes(content: include(call.public_url), sender: agent)
    end

    it 'opens no room for who is in the blacklist, and tells why', :aggregate_failures do
      ContactBlacklist.add!(conversation.contact)

      expect { post path, headers: agent.create_new_auth_token, as: :json }.not_to change(ConversationVideoCall, :count)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body).to include('error' => I18n.t('contact_blacklist.errors.call'), 'blocked_reason' => 'contact_blacklisted')
    end

    it 'reuses the open room instead of opening a second one' do
      post path, headers: agent.create_new_auth_token, as: :json
      first_id = response.parsed_body.dig('payload', 'id')

      expect do
        post path, headers: agent.create_new_auth_token, as: :json
      end.not_to change(conversation.messages, :count)

      expect(response.parsed_body['created']).to be(false)
      expect(response.parsed_body.dig('payload', 'id')).to eq(first_id)
    end

    it 'does not send the link when the reply window is closed' do
      api_channel = create(:channel_api, account: account, additional_attributes: { agent_reply_time_window: '24' })
      closed = create(:conversation, account: account, inbox: api_channel.inbox)
      create(:inbox_member, inbox: closed.inbox, user: agent)

      post "/api/v1/accounts/#{account.id}/conversations/#{closed.display_id}/video_call",
           headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['can_reply']).to be(false)
      expect(response.parsed_body.dig('payload', 'link_sent')).to be(false)
      expect(response.parsed_body.dig('payload', 'link')).to be_present
      expect(closed.messages.outgoing).to be_empty
      expect(closed.messages.activity.count).to eq(1)
    end

    it 'blocks agents who cannot see the conversation' do
      post path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(ConversationVideoCall.count).to eq(0)
    end

    it 'blocks requests without login' do
      post path, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'GET /video_call' do
    it 'returns the open room of the conversation' do
      call = create(:conversation_video_call, conversation: conversation, created_by: agent)

      get path, headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body.dig('payload', 'id')).to eq(call.id)
    end

    it 'returns no room once it expired' do
      create(:conversation_video_call, conversation: conversation, created_by: agent, expires_at: 1.minute.ago)

      get path, headers: agent.create_new_auth_token, as: :json

      expect(response.parsed_body['payload']).to be_nil
    end
  end

  describe 'POST /video_call/send_link' do
    it 'sends the link again' do
      call = create(:conversation_video_call, conversation: conversation, created_by: agent)

      expect do
        post "#{path}/send_link", headers: agent.create_new_auth_token, as: :json
      end.to change(conversation.messages.outgoing, :count).by(1)

      expect(response.parsed_body['sent']).to be(true)
      expect(call.reload.link_sent).to be(true)
    end
  end

  describe 'DELETE /video_call' do
    it 'ends the room, logs the duration and tells the browsers' do
      call = create(:conversation_video_call, conversation: conversation, created_by: agent,
                                              guest_joined_at: 125.seconds.ago)

      expect do
        delete path, headers: agent.create_new_auth_token, as: :json
      end.to have_broadcasted_to("conversation_video_call_#{call.id}").with(from: 'server', kind: 'ended')

      expect(response).to have_http_status(:ok)
      expect(call.reload).to have_attributes(status: 'ended', ended_by: agent, end_reason: 'hangup')
      expect(response.parsed_body.dig('payload', 'link')).to be_nil
      expect(conversation.messages.activity.last.content).to eq("Video call ended by #{agent.available_name} · duration 2:05")
    end

    it 'keeps one line for the call, with its number' do
      post path, headers: agent.create_new_auth_token, as: :json
      call = ConversationVideoCall.last
      line = conversation.messages.activity.sole
      expect(line.content_attributes['conversation_video_call']).to eq('id' => call.id, 'display_id' => call.display_id, 'status' => 'live')

      delete path, headers: agent.create_new_auth_token, as: :json

      expect(conversation.messages.activity.sole).to have_attributes(id: line.id, content: start_with('Video call ended by'))
      expect(line.reload.content_attributes.dig('conversation_video_call', 'status')).to eq('ended')
    end

    it 'returns not found without an open room' do
      delete path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end
  end
end
