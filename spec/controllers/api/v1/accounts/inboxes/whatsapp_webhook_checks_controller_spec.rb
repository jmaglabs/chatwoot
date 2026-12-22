require 'rails_helper'

RSpec.describe 'Verificar webhook API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:whatsapp_channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:whatsapp_inbox) { create(:inbox, account: account, channel: whatsapp_channel) }
  let(:check_service) { instance_double(Whatsapp::WebhookCheckService) }
  let(:path) { "/api/v1/accounts/#{account.id}/inboxes/#{whatsapp_inbox.id}/whatsapp_webhook_check" }

  before do
    Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_CHECK_LOCK, channel_id: whatsapp_channel.id))
    allow(Whatsapp::WebhookCheckService).to receive(:new).and_return(check_service)
    allow(check_service).to receive(:perform).and_return({ state: 'working', checks: [] })
  end

  it 'returns the local check for an administrator without asking Meta' do
    get path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body['state']).to eq('working')
    expect(Whatsapp::WebhookCheckService).to have_received(:new).with(whatsapp_channel)
    expect(check_service).to have_received(:perform).with(live: false)
  end

  it 'asks Meta when live is true' do
    get path, params: { live: true }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:success)
    expect(check_service).to have_received(:perform).with(live: true)
  end

  it 'asks Meta at most once every 30 seconds per inbox' do
    get path, params: { live: true }, headers: admin.create_new_auth_token
    get path, params: { live: true }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:too_many_requests)
    expect(response.parsed_body).to include('error' => 'too_many_checks')
    expect(response.parsed_body['retry_after']).to be_between(1, 30)
    expect(check_service).to have_received(:perform).with(live: true).once

    get path, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:success)
    expect(Redis::Alfred.ttl(format(Redis::Alfred::WHATSAPP_WEBHOOK_CHECK_LOCK, channel_id: whatsapp_channel.id))).to be_between(1, 30)
  end

  it 'is only for administrators' do
    create(:inbox_member, user: agent, inbox: whatsapp_inbox)

    get path, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'is only for WhatsApp Cloud inboxes' do
    other_inbox = create(:inbox, account: account)

    get "/api/v1/accounts/#{account.id}/inboxes/#{other_inbox.id}/whatsapp_webhook_check", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:bad_request)
    expect(check_service).not_to have_received(:perform)
  end
end
