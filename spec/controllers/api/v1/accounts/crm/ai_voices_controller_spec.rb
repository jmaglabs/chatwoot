require 'rails_helper'

# Every call to a voice service is simulated with WebMock: no real key, no paid call.
RSpec.describe 'CRM AI voices API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:ai_agent) { create(:crm_ai_agent, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_voices" }
  let(:ogg) { "OggS\x00\x02#{'a' * 40}".b }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before { create(:crm_ai_setting, :active, account: account) }

  describe 'GET /crm/ai_voices' do
    it 'lists the ElevenLabs voices of the account key' do
      create(:crm_ai_voice_key, account: account)
      stub_request(:get, 'https://api.elevenlabs.io/v2/voices?page_size=100')
        .to_return(status: 200, body: { voices: [{ voice_id: 'v1', name: 'Ana' }], has_more: false }.to_json)

      get path, params: { provider: 'elevenlabs' }, headers: admin.create_new_auth_token

      expect(response.parsed_body).to eq('voices' => [{ 'id' => 'v1', 'name' => 'Ana', 'description' => nil }], 'error_code' => nil)
    end

    it 'lists the Brazilian Inworld voices of the account key' do
      create(:crm_ai_voice_key, account: account, provider: 'inworld', api_key: 'fixture-inworld-key')
      stub_request(:get, 'https://api.inworld.ai/voices/v1/voices')
        .with(query: { filter: 'lang_code = "pt-BR"', pageSize: '200' }, headers: { 'Authorization' => 'Basic fixture-inworld-key' })
        .to_return(status: 200, body: { voices: [{ voiceId: 'voz-ficticia', displayName: 'Bruna', gender: 'female' }] }.to_json)

      get path, params: { provider: 'inworld' }, headers: admin.create_new_auth_token

      expect(response.parsed_body).to eq('voices' => [{ 'id' => 'voz-ficticia', 'name' => 'Bruna', 'description' => 'voz feminina' }],
                                         'error_code' => nil)
    end

    it 'lists the Brazilian Deepgram voices with no call' do
      create(:crm_ai_voice_key, account: account, provider: 'deepgram', api_key: 'fixture-deepgram-key')

      get path, params: { provider: 'deepgram' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['voices'].size).to eq(12)
      expect(response.parsed_body['voices'].first).to eq('id' => 'flux-bianca-pt', 'name' => 'Bianca', 'description' => 'voz feminina')
    end

    it 'reads the list again when the OpenRouter key in use changes, not only the first one saved' do
      create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-1')
      used = create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-2')
      CrmAiSetting.for(account).update!(ai_chain: [{ provider: 'openrouter', key_id: used.id, model: 'openai/gpt-6-luna' }])
      stamps = []
      allow(Rails.cache).to receive(:fetch).and_call_original
      allow(Rails.cache).to receive(:fetch).with(array_including('crm_ai_voices'), any_args) { |name, *| stamps.push(name) && [] }

      get path, params: { provider: 'openrouter' }, headers: admin.create_new_auth_token
      travel_to(1.minute.from_now) { used.update!(api_key: 'fixture-openrouter-3') }
      get path, params: { provider: 'openrouter' }, headers: admin.create_new_auth_token

      expect(stamps.uniq.size).to eq(2)
      expect(stamps.map { |name| name[3] }).to eq([used.id, used.id])
    end

    it 'answers not found for OpenAI, which left the voice services' do
      create(:crm_ai_provider_key, account: account, provider: 'openai')

      get path, params: { provider: 'openai' }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'says when there is no key' do
      get path, params: { provider: 'elevenlabs' }, headers: admin.create_new_auth_token

      expect(response.parsed_body).to eq('voices' => [], 'error_code' => 'no_key')
    end

    it 'gives the error of the service' do
      create(:crm_ai_voice_key, account: account)
      stub_request(:get, %r{api\.elevenlabs\.io/v2/voices}).to_return(status: 401, body: '{}')

      get path, params: { provider: 'elevenlabs' }, headers: admin.create_new_auth_token

      expect(response.parsed_body).to eq('voices' => [], 'error_code' => 'invalid_key')
    end

    it 'answers not found for an unknown service' do
      get path, params: { provider: 'google' }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:not_found)
    end

    it 'is only for administrators' do
      get path, params: { provider: 'deepgram' }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /crm/ai_voices/sample' do
    def sample(headers: admin.create_new_auth_token, **params)
      post "#{path}/sample", params: { agent_id: ai_agent.id, voice_provider: 'elevenlabs', voice_id: 'v1', voice_speed: 1.1 }.merge(params),
                             headers: headers, as: :json
    end

    it 'reads a short sample with the chosen voice and records it as usage' do
      create(:crm_ai_voice_key, account: account)
      request = stub_request(:post, 'https://api.elevenlabs.io/v1/text-to-speech/v1?output_format=opus_48000_64')
                .with(body: hash_including('text' => a_string_starting_with('Olá!'), 'voice_settings' => hash_including('speed' => 1.1)))
                .to_return(status: 200, body: ogg)

      sample

      expect(request).to have_been_requested.once
      expect(response.parsed_body).to include('ok' => true, 'content_type' => 'audio/ogg')
      expect(Base64.strict_decode64(response.parsed_body['audio'])).to eq(ogg)
      expect(CrmAiUsage.sole).to have_attributes(feature: 'voice_sample', provider: 'elevenlabs', status: 'ok')
    end

    it 'refuses a voice or a speed out of the list' do
      sample(voice_id: '../x')
      expect(response).to have_http_status(:unprocessable_content)

      sample(voice_speed: 3)
      expect(response).to have_http_status(:unprocessable_content)
    end

    it 'says why there is no sample' do
      sample

      expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'provider_missing')
    end

    it 'is only for administrators' do
      sample(headers: member.create_new_auth_token)

      expect(response).to have_http_status(:unauthorized)
      expect(a_request(:any, /elevenlabs/)).not_to have_been_made
    end
  end
end
