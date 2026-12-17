require 'rails_helper'

RSpec.describe 'Inbox WhatsApp Flows API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/whatsapp_flows" }
  let!(:flow) { create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Cadastro', synced_at: Time.zone.parse('2026-12-17 10:00')) }

  it 'lists the Flows of the inbox' do
    create(:whatsapp_flow)

    get url, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pluck('name')).to eq(['Cadastro'])
    expect(response.parsed_body).to include('business_account_id' => '123456789', 'synced_at' => flow.synced_at.to_i)
  end

  it 'syncs from Meta' do
    sync = instance_double(Whatsapp::Flows::SyncService, perform: WhatsappFlow.where(id: flow.id))
    allow(Whatsapp::Flows::SyncService).to receive(:new).with(inbox).and_return(sync)

    post "#{url}/sync", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].first['flow_id']).to eq('501')
  end

  it 'shows Meta errors on sync' do
    stub_request(:get, %r{graph.facebook.com/.*/123456789/flows})
      .to_return(status: 401, headers: { 'Content-Type' => 'application/json' }, body: { error: { message: 'Token expirado' } }.to_json)

    post "#{url}/sync", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq('Token expirado')
  end

  it 'returns the preview link' do
    stub_request(:get, %r{graph.facebook.com/v\d+\.\d+/501\?fields=preview})
      .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                 body: { preview: { preview_url: 'https://business.facebook.com/wa/manage/flows/501/preview/?token=x',
                                    expires_at: '2027-01-16T10:00:00+0000' }, id: '501' }.to_json)

    get "#{url}/#{flow.id}/preview", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['preview_url']).to start_with('https://business.facebook.com/')
  end

  it 'saves where each answer is copied' do
    patch "#{url}/#{flow.id}", params: { contact_mapping: { full_name: 'name', email: '', plan: 'email' } },
                               headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(flow.reload.contact_mapping).to eq('full_name' => 'name', 'plan' => 'email')
  end

  it 'rejects an unknown target' do
    patch "#{url}/#{flow.id}", params: { contact_mapping: { full_name: 'phone_number' } }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'is limited to administrators' do
    create(:inbox_member, inbox: inbox, user: agent)

    get url, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses inboxes that are not WhatsApp Cloud API' do
    api_inbox = create(:channel_api, account: account).inbox

    get "/api/v1/accounts/#{account.id}/inboxes/#{api_inbox.id}/whatsapp_flows", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
  end

  it 'lists the Flows of the account for lead rules, to administrators only' do
    get "/api/v1/accounts/#{account.id}/whatsapp_flows", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['payload'].first).to include('name' => 'Cadastro', 'inbox_name' => inbox.name)

    get "/api/v1/accounts/#{account.id}/whatsapp_flows", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
