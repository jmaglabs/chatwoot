# frozen_string_literal: true

require 'rails_helper'

# The voice services faked over HTTP (WebMock): no real key, no paid call.
RSpec.describe Crm::Ai::Voice do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  describe '.ready_providers' do
    it 'lists only the services with a key of the account' do
      expect(described_class.ready_providers(account)).to eq([])

      create(:crm_ai_provider_key, account: account, provider: 'openai')
      expect(described_class.ready_providers(account)).to eq(['openai'])

      create(:crm_ai_voice_key, account: account)
      expect(described_class.ready_providers(account)).to eq(%w[elevenlabs openai])
    end

    it 'leaves out a key turned off and OpenAI with an address of its own' do
      create(:crm_ai_voice_key, account: account, enabled: false)
      create(:crm_ai_provider_key, account: account, provider: 'openai', api_base_url: 'https://llm.example.com/v1')

      expect(described_class.ready_providers(account)).to eq([])
    end
  end

  describe '.content_type_of' do
    it 'knows Ogg and MP3 by the first bytes' do
      expect(described_class.content_type_of("OggS\x00".b)).to eq('audio/ogg')
      expect(described_class.content_type_of('ID3abc')).to eq('audio/mpeg')
      expect(described_class.content_type_of("\xFF\xFB\x90".b)).to eq('audio/mpeg')
      expect(described_class.content_type_of('{"error":1}')).to be_nil
    end
  end

  describe Crm::Ai::Voice::Elevenlabs do
    let(:client) { described_class.new('fixture-voice-key') }

    it 'lists the voices page by page, with their labels' do
      stub_request(:get, 'https://api.elevenlabs.io/v2/voices?page_size=100')
        .with(headers: { 'xi-api-key' => 'fixture-voice-key' })
        .to_return(status: 200, body: { voices: [{ voice_id: 'v1', name: 'Ana', labels: { gender: 'female', accent: 'brazilian' } }],
                                        has_more: true, next_page_token: 'p2' }.to_json)
      stub_request(:get, 'https://api.elevenlabs.io/v2/voices?page_size=100&next_page_token=p2')
        .to_return(status: 200, body: { voices: [{ voice_id: 'v2', name: 'Bruno' }, { voice_id: '../x', name: 'Ruim' }], has_more: false }.to_json)

      expect(client.voices.map(&:to_h)).to eq([{ id: 'v1', name: 'Ana', description: 'female, brazilian' },
                                               { id: 'v2', name: 'Bruno', description: nil }])
    end

    it 'tests the key with a list that costs nothing' do
      stub_request(:get, 'https://api.elevenlabs.io/v2/voices?page_size=1').to_return(status: 401, body: '{}')

      expect(client.test_connection).to eq('invalid_key')
    end

    it 'refuses a voice id that is not one' do
      expect { client.speak('Oi', voice: '../admin', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'bad_answer')
    end
  end

  describe Crm::Ai::Voice::Openai do
    let(:client) { described_class.new('fixture-provider-key') }

    it 'has a fixed list of voices and maps no credits' do
      expect(client.voices.first.to_h).to eq(id: 'alloy', name: 'Alloy', description: nil)
      stub_request(:post, 'https://api.openai.com/v1/audio/speech')
        .to_return(status: 429, body: { error: { code: 'insufficient_quota' } }.to_json)

      expect { client.speak('Oi', voice: 'coral', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'no_credits')
    end

    it 'tests the key by reading the model' do
      stub_request(:get, 'https://api.openai.com/v1/models/gpt-4o-mini-tts').to_return(status: 200, body: '{"id":"gpt-4o-mini-tts"}')

      expect(client.test_connection).to be_nil
    end
  end
end
