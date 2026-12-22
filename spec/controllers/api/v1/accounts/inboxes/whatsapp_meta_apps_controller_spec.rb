require 'rails_helper'

RSpec.describe 'App da Meta da caixa API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:whatsapp_channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:whatsapp_inbox) { create(:inbox, account: account, channel: whatsapp_channel) }
  let(:api_client) { instance_double(Whatsapp::FacebookApiClient) }
  let(:path) { "/api/v1/accounts/#{account.id}/inboxes/#{whatsapp_inbox.id}/whatsapp_meta_app" }
  let(:refused) { RuntimeError.new('App fetch with app token failed: {"error":{"message":"Invalid OAuth access token signature.","code":190}}') }

  before do
    whatsapp_channel.update_column(:provider_config, whatsapp_channel.provider_config.merge( # rubocop:disable Rails/SkipsModelValidations
                                                       'business_account_id' => '2002', 'app_secret' => 'fake-old-secret', 'source' => 'manual'
                                                     ))
    allow(Whatsapp::FacebookApiClient).to receive(:new).and_return(api_client)
    allow(api_client).to receive(:fetch_token_app).and_return({ 'id' => '3003', 'name' => 'App QA' })
    allow(api_client).to receive(:fetch_subscribed_apps).and_return(
      { 'data' => [{ 'whatsapp_business_api_data' => { 'id' => '3003', 'name' => 'App QA' } },
                   { 'whatsapp_business_api_data' => { 'id' => '4004', 'name' => 'Outro app' } }] }
    )
    allow(api_client).to receive(:fetch_app_with_secret).and_raise(refused)
    allow(api_client).to receive(:fetch_app_with_secret).with('3003', 'fake-new-secret').and_return({ 'id' => '3003', 'name' => 'App QA' })
    allow(api_client).to receive(:fetch_app_with_secret).with('4004', 'fake-other-secret').and_return({ 'id' => '4004', 'name' => 'Outro app' })
    allow_any_instance_of(Channel::Whatsapp).to receive(:validate_provider_config).and_return(true) # rubocop:disable RSpec/AnyInstance
  end

  def provider_config
    whatsapp_channel.reload.provider_config
  end

  it 'shows the app of the token while no App ID is saved, without any secret' do
    get path, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.headers['Cache-Control']).to include('no-store')
    expect(response.parsed_body).to include('app_id' => '3003', 'app_name' => 'App QA', 'source' => 'token', 'editable' => true,
                                            'secret_configured' => true, 'token_app' => nil)
    expect(response.body).not_to include('fake-old-secret')
  end

  it 'saves the App ID and the secret when Meta confirms they match' do
    patch path, params: { app_id: '3003', app_secret: 'fake-new-secret' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('app_id' => '3003', 'app_name' => 'App QA', 'source' => 'saved', 'secret_matches' => true)
    expect(provider_config).to include('meta_app_id' => '3003', 'meta_app_name' => 'App QA', 'app_secret' => 'fake-new-secret')
    expect(response.body).not_to include('fake-new-secret')
  end

  it 'refuses a secret of another app, says whose it is and saves nothing' do
    patch path, params: { app_id: '3003', app_secret: 'fake-other-secret' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'secret_mismatch', 'app' => { 'id' => '3003', 'name' => 'App QA' },
                                       'owner' => { 'id' => '4004', 'name' => 'Outro app' })
    expect(provider_config).to include('app_secret' => 'fake-old-secret')
    expect(provider_config).not_to have_key('meta_app_id')
  end

  it 'does not save when Meta does not answer' do
    allow(api_client).to receive(:fetch_app_with_secret).with('3003', 'fake-new-secret')
                                                        .and_raise(RuntimeError, 'App fetch with app token failed: {"error":{"code":2}}')

    patch path, params: { app_id: '3003', app_secret: 'fake-new-secret' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:service_unavailable)
    expect(provider_config).to include('app_secret' => 'fake-old-secret')
  end

  it 'saves only the App ID and tells whether the saved secret is of that app' do
    patch path, params: { app_id: '4004' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:success)
    expect(response.parsed_body).to include('app_id' => '4004', 'app_name' => 'Outro app', 'secret_matches' => false,
                                            'token_app' => { 'id' => '3003', 'name' => 'App QA' })
    expect(provider_config).to include('meta_app_id' => '4004', 'app_secret' => 'fake-old-secret')
  end

  it 'refuses an App ID that is not a number' do
    patch path, params: { app_id: 'abc' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'invalid_app_id')
  end

  it 'does not edit embedded signup inboxes' do
    whatsapp_channel.update_column(:provider_config, whatsapp_channel.provider_config.merge('source' => 'embedded_signup')) # rubocop:disable Rails/SkipsModelValidations

    patch path, params: { app_id: '3003' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:bad_request)
    expect(response.parsed_body).to eq('error' => 'not_editable')
  end

  it 'is only for administrators' do
    create(:inbox_member, user: agent, inbox: whatsapp_inbox)

    patch path, params: { app_id: '3003' }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:forbidden)
  end

  it 'is only for WhatsApp Cloud inboxes' do
    other_inbox = create(:inbox, account: account)

    get "/api/v1/accounts/#{account.id}/inboxes/#{other_inbox.id}/whatsapp_meta_app", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:bad_request)
  end
end
