require 'rails_helper'

# Every call to the AI and to the voice service is simulated with WebMock: no real key, no paid call.
RSpec.describe 'CRM AI voice talk API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_voice_talk" }
  let(:openai_url) { 'https://api.openai.com/v1/audio/transcriptions' }
  let(:audio) { Rack::Test::UploadedFile.new(file_fixture('audio/tone.ogg'), 'audio/ogg') }
  let(:coordinator) { CrmAiTeamAgent.for(account, 'coordinator') }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before do
    create(:crm_ai_setting, :active, account: account)
    coordinator.update!(enabled: true)
  end

  def transcribe(user: admin, file: audio)
    post "#{path}/transcribe", params: { audio: file }, headers: user.create_new_auth_token
  end

  def heard(text)
    stub_request(:post, openai_url).to_return(status: 200, body: { text: text }.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def answer_of(user, content: '**Plano**: 1. Postar [hoje](https://example.com)')
    thread = CrmAiTeamThread.create!(account: account, user: user)
    thread.messages.create!(account: account, role: 'assistant', agent_kind: 'coordinator', content: content)
  end

  describe 'who may talk' do
    it 'refuses somebody who may not talk to the Agente geral' do
      transcribe(user: member)

      expect(response).to have_http_status(:forbidden)
    end

    it 'refuses everybody while the Agente geral is off' do
      coordinator.update!(enabled: false)

      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'GET /crm/ai_voice_talk' do
    it 'says what blocks it before any call' do
      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body).to include('blocked' => 'provider_missing', 'price_per_minute_cents' => nil, 'voices' => [],
                                              'max_seconds' => 60)
    end

    it 'gives the price of a minute of audio' do
      choose_main_ai(account)

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body).to include('blocked' => nil, 'price_per_minute_cents' => 0.45)
    end

    it 'says when the AI of the account takes no audio' do
      choose_main_ai(account, 'anthropic', 'claude-sonnet-5')

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body).to include('blocked' => 'audio_not_accepted')
    end

    it 'offers the voice already chosen on an agent, once, while its service has a key' do
      create(:crm_ai_voice_key, account: account)
      first = create(:crm_ai_agent, account: account, name: 'Ana', voice_provider: 'elevenlabs', voice_id: 'v1')
      create(:crm_ai_agent, account: account, name: 'Bia', voice_provider: 'elevenlabs', voice_id: 'v1')
      create(:crm_ai_agent, account: account, name: 'Caio', voice_provider: 'deepgram')

      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['voices']).to eq([{ 'agent_id' => first.id, 'agent_name' => 'Ana', 'provider' => 'elevenlabs',
                                                      'price_per_thousand_cents' => 8.0 }])
    end
  end

  describe 'POST /crm/ai_voice_talk/transcribe' do
    it 'turns the turn into text with the AI of the account and records the cost apart' do
      choose_main_ai(account)
      heard(' Como está o mês? ')

      transcribe

      expect(response.parsed_body).to eq('text' => 'Como está o mês?')
      expect(CrmAiUsage.sole).to have_attributes(feature: 'voice_talk', status: 'ok', source_type: 'CrmAiTeamAgent')
    end

    it 'says when nobody spoke' do
      choose_main_ai(account)
      heard('')

      transcribe

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('error_code' => 'no_speech')
    end

    it 'makes no call without an AI' do
      transcribe

      expect(response.parsed_body).to eq('error_code' => 'provider_missing')
      expect(a_request(:post, openai_url)).not_to have_been_made
    end

    it 'refuses what is not an audio' do
      choose_main_ai(account)

      transcribe(file: 'not a file')

      expect(response.parsed_body).to eq('error_code' => 'audio_unreadable')
    end
  end

  describe 'POST /crm/ai_voice_talk/speak' do
    let(:ogg) { "OggS\x00\x02#{'a' * 40}".b }
    let(:speaker) { create(:crm_ai_agent, account: account, voice_provider: 'elevenlabs', voice_id: 'v1') }

    before do
      create(:crm_ai_voice_key, account: account)
      stub_request(:post, %r{\Ahttps://api\.elevenlabs\.io/v1/text-to-speech/v1}).to_return(status: 200, body: ogg)
    end

    def speak(message, agent_id: speaker.id)
      post "#{path}/speak", params: { message_id: message.id, agent_id: agent_id }, headers: admin.create_new_auth_token, as: :json
    end

    it 'reads an answer of the own chat, without the Markdown marks' do
      speak(answer_of(admin))

      expect(response.parsed_body).to eq('audio' => Base64.strict_encode64(ogg), 'content_type' => 'audio/ogg')
      expect(a_request(:post, /elevenlabs/).with { |request| JSON.parse(request.body)['text'] == 'Plano: 1. Postar hoje' })
        .to have_been_made
      expect(CrmAiUsage.sole).to have_attributes(feature: 'voice_talk', provider: 'elevenlabs', status: 'ok')
    end

    it 'does not read the chat of someone else' do
      speak(answer_of(create(:user, account: account, role: :administrator)))

      expect(response).to have_http_status(:not_found)
      expect(a_request(:post, /elevenlabs/)).not_to have_been_made
    end

    it 'refuses a voice no agent has' do
      speak(answer_of(admin), agent_id: 0)

      expect(response.parsed_body).to eq('error_code' => 'voice_invalid')
    end
  end
end
