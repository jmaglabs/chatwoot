require 'rails_helper'

RSpec.describe 'Conversation WhatsApp Flows API', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, assignee: agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/whatsapp_flows" }
  let!(:flow) { create(:whatsapp_flow, inbox: inbox, name: 'Cadastro') }

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :incoming)
  end

  it 'lists the published Flows of the inbox and the window state' do
    create(:whatsapp_flow, inbox: inbox, status: 'DRAFT')
    create(:whatsapp_flow, inbox: inbox, status: 'PUBLISHED', removed_at: Time.current)

    get url, headers: agent.create_new_auth_token, as: :json

    expect(response.parsed_body['can_reply']).to be(true)
    expect(response.parsed_body['payload'].pluck('name')).to eq(['Cadastro'])
  end

  it 'sends a Flow' do
    post url, params: { whatsapp_flow_id: flow.id, body: 'Preencha', cta: 'Abrir', screen: 'WELCOME', data: { origem: 'chat' } },
              headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    message = conversation.messages.last
    expect(message.content_attributes['whatsapp_flow']).to include('screen' => 'WELCOME', 'data' => { 'origem' => 'chat' })
  end

  it 'explains why it cannot send' do
    post url, params: { whatsapp_flow_id: flow.id, body: 'Preencha', cta: '', screen: 'WELCOME' }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to be_present
  end

  it 'follows the conversation permission' do
    post url, params: { whatsapp_flow_id: flow.id, body: 'Preencha', cta: 'Abrir', screen: 'WELCOME' },
              headers: outsider.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
