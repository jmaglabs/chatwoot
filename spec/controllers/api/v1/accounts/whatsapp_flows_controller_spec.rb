require 'rails_helper'

RSpec.describe 'Account WhatsApp Flows API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/whatsapp_flows" }

  it 'lists the Flows of every inbox of the account with the inbox name' do
    channel = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
    flow = create(:whatsapp_flow, inbox: channel.inbox, flow_id: '501', name: 'Cadastro')
    create(:whatsapp_flow)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to eq(
      [{ 'id' => flow.id, 'inbox_id' => channel.inbox.id, 'flow_id' => '501', 'name' => 'Cadastro',
         'status' => 'PUBLISHED', 'inbox_name' => channel.inbox.name }]
    )
  end

  it 'is for administrators only' do
    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end
end
