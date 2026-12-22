require 'rails_helper'

describe Whatsapp::AppWebhookQueries do
  let(:api_client) { Whatsapp::FacebookApiClient.new('fake_user_token') }

  before { allow(GlobalConfigService).to receive(:load).with('WHATSAPP_API_VERSION', 'v22.0').and_return('v22.0') }

  it 'reads the app of the token' do
    stub_request(:get, 'https://graph.facebook.com/v22.0/app')
      .with(headers: { 'Authorization' => 'Bearer fake_user_token' })
      .to_return(status: 200, body: { id: '3003', name: 'App QA' }.to_json, headers: { 'Content-Type' => 'application/json' })

    expect(api_client.fetch_token_app).to eq('id' => '3003', 'name' => 'App QA')
  end

  it 'reads the app webhook with the app token' do
    stub_request(:get, 'https://graph.facebook.com/v22.0/3003/subscriptions')
      .with(query: { access_token: '3003|fake_secret' })
      .to_return(status: 200, body: { data: [{ object: 'whatsapp_business_account' }] }.to_json,
                 headers: { 'Content-Type' => 'application/json' })

    expect(api_client.fetch_app_subscriptions('3003', 'fake_secret')['data'].first['object']).to eq('whatsapp_business_account')
  end

  it 'raises with the Meta error body when the app token is refused' do
    stub_request(:get, 'https://graph.facebook.com/v22.0/3003/subscriptions')
      .with(query: hash_including({}))
      .to_return(status: 400, body: { error: { message: 'Invalid OAuth access token signature.', code: 190 } }.to_json)

    expect { api_client.fetch_app_subscriptions('3003', 'wrong') }.to raise_error(/App webhook subscriptions fetch failed: .*"code":190/)
  end

  it 'confirms the app secret with the app token' do
    stub_request(:get, 'https://graph.facebook.com/v22.0/3003')
      .with(query: { fields: 'id,name', access_token: '3003|fake_secret' })
      .to_return(status: 200, body: { id: '3003', name: 'App QA' }.to_json, headers: { 'Content-Type' => 'application/json' })

    expect(api_client.fetch_app_with_secret('3003', 'fake_secret')).to eq('id' => '3003', 'name' => 'App QA')
  end

  it 'raises with the Meta error body when the secret is not the one of the app' do
    stub_request(:get, 'https://graph.facebook.com/v22.0/3003')
      .with(query: hash_including({}))
      .to_return(status: 400, body: { error: { message: 'Invalid OAuth access token signature.', code: 190 } }.to_json)

    expect { api_client.fetch_app_with_secret('3003', 'wrong') }.to raise_error(/App fetch with app token failed: .*"code":190/)
  end
end
