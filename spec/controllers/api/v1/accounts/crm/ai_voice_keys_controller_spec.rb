require 'rails_helper'

# Every call to a voice service is simulated with WebMock: no real key, no paid call.
RSpec.describe 'CRM AI voice keys API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_voice_keys" }
  let(:fixture_key) { 'fixture-voice-key-7aBc' }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def save_key(provider, headers: admin.create_new_auth_token, **attributes)
    put "#{path}/#{provider}", params: { crm_ai_voice_key: attributes }, headers: headers, as: :json
  end

  def provider_row(provider)
    response.parsed_body['voice']['providers'].find { |row| row['id'] == provider }
  end

  it 'saves the key and returns only its end, with OpenAI ready by the key of Provedores' do
    create(:crm_ai_provider_key, account: account, provider: 'openai')

    save_key('elevenlabs', api_key: fixture_key)

    expect(response).to have_http_status(:ok)
    expect(provider_row('elevenlabs')).to include('own_key' => true, 'key_present' => true, 'key_hint' => '7aBc', 'enabled' => true, 'ready' => true)
    expect(provider_row('openai')).to include('own_key' => false, 'ready' => true)
    expect(response.body).not_to include('fixture-')
    expect(CrmAiVoiceKey.sole.api_key).to eq(fixture_key)
  end

  it 'turns the service off and keeps the key when the field comes blank' do
    key = create(:crm_ai_voice_key, account: account, api_key: fixture_key)

    save_key('elevenlabs', api_key: '', enabled: false)

    expect(key.reload).to have_attributes(api_key: fixture_key, enabled: false)
    expect(provider_row('elevenlabs')).to include('enabled' => false, 'ready' => false)
  end

  it 'refuses a key with spaces' do
    save_key('elevenlabs', api_key: 'fixture key with spaces')

    expect(response).to have_http_status(:unprocessable_content)
  end

  it 'answers not found for a service without a key of its own' do
    save_key('openai', api_key: fixture_key)

    expect(response).to have_http_status(:not_found)
  end

  it 'is only for administrators' do
    save_key('elevenlabs', api_key: fixture_key, headers: agent.create_new_auth_token)

    expect(response).to have_http_status(:unauthorized)
    expect(CrmAiVoiceKey.count).to eq(0)
  end

  it 'removes the key' do
    create(:crm_ai_voice_key, account: account)

    delete "#{path}/elevenlabs", headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(CrmAiVoiceKey.count).to eq(0)
    expect(provider_row('elevenlabs')).to include('key_present' => false, 'ready' => false)
  end

  it 'tests a typed key with a call that costs nothing' do
    request = stub_request(:get, 'https://api.elevenlabs.io/v2/voices?page_size=1')
              .with(headers: { 'xi-api-key' => fixture_key }).to_return(status: 200, body: '{"voices":[]}')

    post "#{path}/elevenlabs/test_connection", params: { api_key: fixture_key }, headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('ok' => true, 'error_code' => nil)
    expect(request).to have_been_requested
    expect(CrmAiUsage.count).to eq(0)
  end

  it 'says when there is no key to test' do
    post "#{path}/elevenlabs/test_connection", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'no_key')
  end
end
