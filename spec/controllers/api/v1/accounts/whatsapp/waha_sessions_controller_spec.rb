require 'rails_helper'

RSpec.describe 'WAHA sessions API', type: :request do
  let(:account) { create(:account) }
  let(:administrator) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) { create_waha_channel(account: account) }
  let(:inbox) { channel.inbox }
  let(:session) { channel.provider_config['session'] }
  let(:base_path) { "/api/v1/accounts/#{account.id}/whatsapp/waha/#{inbox.id}" }

  def stub_session(status)
    stub_request(:get, waha_url("/api/sessions/#{session}"))
      .to_return(status: 200, body: { name: session, status: status }.to_json, headers: waha_json_headers)
  end

  it 'returns the session state with the QR code to an administrator' do
    stub_session('SCAN_QR_CODE')
    stub_request(:get, waha_url("/api/#{session}/auth/qr?format=image"))
      .to_return(status: 200, body: { mimetype: 'image/png', data: 'UVI=' }.to_json, headers: waha_json_headers)

    get "#{base_path}/session", headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('status' => 'SCAN_QR_CODE', 'connected' => false, 'qr_code' => 'data:image/png;base64,UVI=')
  end

  it 'does not let agents manage the session' do
    get "#{base_path}/session", headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns not found for inboxes that are not WAHA' do
    api_inbox = create(:inbox, account: account)

    get "/api/v1/accounts/#{account.id}/whatsapp/waha/#{api_inbox.id}/session", headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:not_found)
  end

  it 'restarts the session for a new QR code' do
    stub_session('FAILED')
    restart = stub_request(:post, waha_url("/api/sessions/#{session}/restart")).to_return(status: 201, body: '{}', headers: waha_json_headers)

    post "#{base_path}/reconnect", headers: administrator.create_new_auth_token, as: :json

    expect(restart).to have_been_requested
    expect(response).to have_http_status(:ok)
  end

  it 'logs the phone out' do
    logout = stub_request(:post, waha_url("/api/sessions/#{session}/logout")).to_return(status: 201, body: '{}', headers: waha_json_headers)
    stub_session('STOPPED')

    post "#{base_path}/disconnect", headers: administrator.create_new_auth_token, as: :json

    expect(logout).to have_been_requested
    expect(response.parsed_body['status']).to eq('STOPPED')
  end

  it 'returns the WAHA error as unprocessable' do
    stub_request(:get, waha_url("/api/sessions/#{session}")).to_return(status: 500, body: { message: 'boom' }.to_json, headers: waha_json_headers)

    get "#{base_path}/session", headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq('WAHA returned HTTP 500: boom')
  end

  it 'creates a WAHA inbox and its session from the inbox API' do
    stub_waha_config
    stub_waha_session_setup

    post "/api/v1/accounts/#{account.id}/inboxes",
         params: { name: 'WhatsApp Loja', channel: { type: 'whatsapp', provider: 'waha', phone_number: '+5511955554444',
                                                     provider_config: { session: 'cw_999_hijack' } } },
         headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    created = Inbox.find(response.parsed_body['id']).channel
    expect(created.provider).to eq('waha')
    expect(created.provider_config['session']).to start_with("cw_#{account.id}_")
    expect(WebMock).to have_requested(:post, waha_url('/api/sessions'))
  end

  it 'refuses to create a WAHA inbox while WAHA is off in the Super Admin' do
    stub_waha_config(enabled: false)

    post "/api/v1/accounts/#{account.id}/inboxes",
         params: { name: 'WhatsApp Loja', channel: { type: 'whatsapp', provider: 'waha', phone_number: '+5511955554444' } },
         headers: administrator.create_new_auth_token, as: :json

    expect(response).not_to have_http_status(:ok)
    expect(Channel::Whatsapp.where(provider: 'waha')).to be_empty
  end

  it 'hides the webhook token and HMAC key in the inbox payload' do
    get "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}", headers: administrator.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    config = response.parsed_body['provider_config']
    expect(config).to include('session' => session)
    expect(config).not_to have_key('webhook_token')
    expect(config).not_to have_key('hmac_key')
    expect(response.body).not_to include(channel.provider_config['hmac_key'])
  end
end
