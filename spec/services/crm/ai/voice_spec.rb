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
    it 'lists only the services with a key of the account, never OpenAI' do
      create(:crm_ai_provider_key, account: account, provider: 'openai')
      expect(described_class.ready_providers(account)).to eq([])

      create(:crm_ai_voice_key, account: account, provider: 'deepgram')
      create(:crm_ai_voice_key, account: account)
      expect(described_class.ready_providers(account)).to eq(%w[elevenlabs deepgram])
    end

    it 'leaves out a key turned off' do
      create(:crm_ai_voice_key, account: account, enabled: false)

      expect(described_class.ready_providers(account)).to eq([])
    end
  end

  describe '.price_per_thousand' do
    it 'gives the price of each service per 1.000 characters' do
      expect(described_class::PROVIDER_IDS.index_with { |id| described_class.price_per_thousand(id) })
        .to eq('elevenlabs' => 0.08, 'inworld' => 0.02, 'deepgram' => 0.045, 'openrouter' => 0.04)
      expect(described_class.price_per_thousand('openai')).to be_nil
    end

    it 'gives the dearest model of a service with several, and the same price for one model' do
      expect(described_class.max_price_per_thousand('openrouter')).to eq(0.08)
      expect(described_class.max_price_per_thousand('elevenlabs')).to eq(0.08)
      expect(described_class.max_price_per_thousand('openai')).to be_nil
    end
  end

  describe '.model_for' do
    it 'gives the OpenRouter model of the voice, and the fixed model of the other services' do
      expect(described_class.model_for('openrouter', 'eleven-v3--sarah')).to eq('elevenlabs/eleven-v3')
      expect(described_class.model_for('openrouter', 'eleven-x--sarah')).to be_nil
      expect(described_class.model_for('elevenlabs', 'voz123')).to eq('eleven_multilingual_v2')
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

  describe Crm::Ai::Voice::Inworld do
    let(:client) { described_class.new('fixture-inworld-key') }
    let(:voices_url) { 'https://api.inworld.ai/voices/v1/voices' }

    it 'lists the Brazilian voices page by page' do
      stub_request(:get, voices_url).with(query: { filter: 'lang_code = "pt-BR"', pageSize: '200' })
                                    .to_return(status: 200, body: { voices: [{ voiceId: 'v1', displayName: 'Bruna', gender: 'female' }],
                                                                    nextPageToken: 'p2' }.to_json)
      stub_request(:get, voices_url).with(query: { filter: 'lang_code = "pt-BR"', pageSize: '200', pageToken: 'p2' })
                                    .to_return(status: 200, body: { voices: [{ voiceId: 'v2', displayName: 'Tiago', gender: 'robot' },
                                                                             { voiceId: '../x', displayName: 'Ruim' }] }.to_json)

      expect(client.voices.map(&:to_h)).to eq([{ id: 'v1', name: 'Bruna', description: 'female voice' },
                                               { id: 'v2', name: 'Tiago', description: nil }])
    end

    it 'tests the key with a list that costs nothing' do
      stub_request(:get, voices_url).with(query: { pageSize: '1' }, headers: { 'Authorization' => 'Basic fixture-inworld-key' })
                                    .to_return(status: 403, body: '{}')

      expect(client.test_connection).to eq('invalid_key')
    end

    it 'refuses an answer without audio' do
      stub_request(:post, 'https://api.inworld.ai/tts/v1/voice').to_return(status: 200, body: { audioContent: '' }.to_json)

      expect { client.speak('Oi', voice: 'v1', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'bad_answer')
    end
  end

  describe Crm::Ai::Voice::Deepgram do
    let(:client) { described_class.new('fixture-deepgram-key') }

    it 'has the fixed list of Brazilian voices and maps no credits' do
      expect(client.voices.first.to_h).to eq(id: 'flux-bianca-pt', name: 'Bianca', description: 'female voice')
      expect(client.voices.map(&:id)).to all(end_with('-pt'))
      stub_request(:post, %r{\Ahttps://api\.deepgram\.com/v2/speak\?}).to_return(status: 402, body: '{}')

      expect { client.speak('Oi', voice: 'flux-bruno-pt', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'no_credits')
    end

    it 'refuses a voice of another list' do
      expect { client.speak('Oi', voice: 'aura-2-zeus-en', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'bad_answer')
    end

    it 'tests the key by reading its projects' do
      stub_request(:get, 'https://api.deepgram.com/v1/projects').with(headers: { 'Authorization' => 'Token fixture-deepgram-key' })
                                                                .to_return(status: 200, body: '{"projects":[]}')

      expect(client.test_connection).to be_nil
    end
  end

  describe Crm::Ai::Voice::Openrouter do
    let(:client) { described_class.new('fixture-openrouter-voice-key') }
    let(:speech_url) { 'https://openrouter.ai/api/v1/audio/speech' }
    let(:mp3) { "ID3#{'a' * 40}".b }

    # The shape of GET /api/v1/audio/speech/models (OpenRouter, 23/12/2026), cut down.
    def speech_model(id, voices, speed: true)
      parameters = { voice: { type: 'enum', values: voices }, response_format: { type: 'enum', values: %w[mp3 pcm] } }
      parameters[:speed] = { type: 'range', min: 0.7, max: 1.2 } if speed
      { id: id, name: "ElevenLabs: #{id}", output_modalities: [{ type: 'speech', supported_parameters: parameters }] }
    end

    it 'lists the premade voices of each model of the public list, with the model and its price' do
      stub_request(:get, 'https://openrouter.ai/api/v1/audio/speech/models')
        .to_return(status: 200, body: { data: [speech_model('elevenlabs/eleven-v4-turbo', %w[george sarah], speed: false),
                                               speech_model('elevenlabs/eleven-v3', %w[sarah ../x]),
                                               speech_model('elevenlabs/eleven-flash-v2', %w[adam]),
                                               speech_model('openai/gpt-4o-mini-tts', %w[alloy])] }.to_json)

      expect(client.voices.map(&:to_h)).to eq(
        [{ id: 'eleven-v4-turbo--george', name: 'George', description: 'Eleven v4 Turbo', group: 'Eleven v4 Turbo',
           price_per_thousand: 0.04, speed: false },
         { id: 'eleven-v4-turbo--sarah', name: 'Sarah', description: 'Eleven v4 Turbo', group: 'Eleven v4 Turbo',
           price_per_thousand: 0.04, speed: false },
         { id: 'eleven-v3--sarah', name: 'Sarah', description: 'Eleven v3', group: 'Eleven v3', price_per_thousand: 0.08, speed: true }]
      )
      expect(a_request(:get, 'https://openrouter.ai/api/v1/audio/speech/models').with(headers: { 'Authorization' => /.+/ }))
        .not_to have_been_made
    end

    it 'tests the key by reading it, which costs nothing' do
      stub_request(:get, 'https://openrouter.ai/api/v1/key')
        .with(headers: { 'Authorization' => 'Bearer fixture-openrouter-voice-key' })
        .to_return(status: 200, body: { data: { label: 'fixture' } }.to_json)

      expect(client.test_connection).to be_nil
    end

    it 'says the key is wrong' do
      stub_request(:get, 'https://openrouter.ai/api/v1/key').to_return(status: 401, body: '{}')

      expect(client.test_connection).to eq('invalid_key')
    end

    it 'reads in MP3 with the model and the voice, without a speed the model does not have' do
      request = stub_request(:post, speech_url)
                .with(headers: { 'Authorization' => 'Bearer fixture-openrouter-voice-key' },
                      body: { model: 'elevenlabs/eleven-v4-turbo', input: 'Oi', voice: 'george', response_format: 'mp3' }.to_json)
                .to_return(status: 200, body: mp3)

      expect(client.speak('Oi', voice: 'eleven-v4-turbo--george', speed: 1.1)).to eq(mp3)
      expect(request).to have_been_requested.once
    end

    it 'sends the speed to a model that has it' do
      request = stub_request(:post, speech_url)
                .with(body: hash_including('model' => 'elevenlabs/eleven-v3', 'voice' => 'sarah', 'speed' => 0.9))
                .to_return(status: 200, body: mp3)

      client.speak('Oi', voice: 'eleven-v3--sarah', speed: BigDecimal('0.9'))
      expect(request).to have_been_requested.once
    end

    it 'refuses a voice outside the list and maps no credits' do
      expect { client.speak('Oi', voice: 'eleven-x--george', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'bad_answer')
      expect { client.speak('Oi', voice: 'eleven-v3--../x', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'bad_answer')
      stub_request(:post, speech_url).to_return(status: 402, body: '{}')

      expect { client.speak('Oi', voice: 'eleven-v3--sarah', speed: 1) }.to raise_error(Crm::Ai::Voice::Provider::Error, 'no_credits')
    end
  end
end
