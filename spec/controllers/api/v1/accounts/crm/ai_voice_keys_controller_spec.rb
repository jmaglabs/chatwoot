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

  it 'saves the key and returns only its end, with the price of each service and no OpenAI' do
    create(:crm_ai_provider_key, account: account, provider: 'openai')

    save_key('elevenlabs', api_key: fixture_key)

    expect(response).to have_http_status(:ok)
    expect(provider_row('elevenlabs')).to include('key_present' => true, 'key_hint' => '7aBc', 'enabled' => true, 'ready' => true,
                                                  'price_per_thousand' => 0.08, 'default_voice' => nil, 'speed' => true)
    expect(provider_row('inworld')).to include('key_present' => false, 'ready' => false, 'price_per_thousand' => 0.02)
    expect(provider_row('deepgram')).to include('ready' => false, 'price_per_thousand' => 0.045, 'default_voice' => 'flux-bianca-pt')
    expect(provider_row('openai')).to be_nil
    expect(response.body).not_to include('fixture-')
    expect(CrmAiVoiceKey.sole.api_key).to eq(fixture_key)
  end

  it 'saves the keys of Inworld and Deepgram, each in its own row' do
    save_key('inworld', api_key: 'fixture-inworld-key-1111')
    save_key('deepgram', api_key: 'fixture-deepgram-key-2222')

    expect(provider_row('inworld')).to include('key_hint' => '1111', 'ready' => true)
    expect(provider_row('deepgram')).to include('key_hint' => '2222', 'ready' => true)
    expect(CrmAiVoiceKey.order(:provider).pluck(:provider)).to eq(%w[deepgram inworld])
  end

  it 'keeps several keys of OpenRouter, but one of each voice service' do
    [%w[openrouter 1111], %w[openrouter 2222], %w[elevenlabs 3333]].each do |provider, ending|
      post path, params: { crm_ai_voice_key: { provider: provider, name: ending, api_key: "#{fixture_key}#{ending}" } },
                 headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end
    openrouter = response.parsed_body['provider_status']['providers'].find { |row| row['id'] == 'openrouter' }
    expect(openrouter['keys'].map { |key| key.values_at('name', 'key_hint', 'enabled') }).to eq([['1111', '1111', true], ['2222', '2222', true]])

    post path, params: { crm_ai_voice_key: { provider: 'elevenlabs', api_key: fixture_key } }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.voice_key_exists', locale: account.locale))

    second = CrmAiVoiceKey.where(provider: 'openrouter').order(:id).last
    save_key(second.id, enabled: false)
    expect(CrmAiVoiceKey.where(provider: 'openrouter').order(:id).pluck(:enabled)).to eq([true, false])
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

  it 'answers not found for OpenAI, which left the voice services' do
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
