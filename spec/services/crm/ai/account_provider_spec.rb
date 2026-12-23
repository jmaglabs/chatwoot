# frozen_string_literal: true

require 'rails_helper'

# OpenRouter as an AI provider: one key (kept with the voice keys) for everything.
# Every call is faked with WebMock: invented key and models, no paid call.
RSpec.describe Crm::Ai::AccountProvider do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:chat_url) { 'https://openrouter.ai/api/v1/chat/completions' }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def openrouter_key(**attributes)
    create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key', **attributes)
  end

  describe 'the OpenRouter key' do
    it 'is the voice key, ready only while it is turned on' do
      expect(described_class.ready_providers(account)).to eq([])

      key = openrouter_key
      create(:crm_ai_provider_key, account: account, provider: 'gemini')
      expect(described_class.ready_providers(account)).to contain_exactly('gemini', 'openrouter')
      expect(described_class.key_for(account, 'openrouter')).to eq(key)
      expect(described_class.key_for(create(:account), 'openrouter')).to be_nil

      key.update!(enabled: false)
      expect(described_class.ready_providers(account)).to eq(['gemini'])
      expect(described_class.key_for(account, 'openrouter')).to be_nil
      expect(described_class.key_for(account, 'elevenlabs')).to be_nil
    end

    it 'takes "maker/model" ids, and the other providers keep theirs' do
      expect(described_class.valid_model?('openrouter', 'acme/luna-mini')).to be(true)
      expect(described_class.valid_model?('openrouter', '~acme/luna-latest')).to be(true)
      expect(described_class.valid_model?('openrouter', 'acme/free:free')).to be(true)
      expect(described_class.valid_model?('openrouter', 'gpt-6-luna')).to be(false)
      expect(described_class.valid_model?('openrouter', 'acme/../x y')).to be(false)
      expect(described_class.valid_model?('openai', 'acme/luna-mini')).to be(false)
    end

    it 'accepts both forms where any provider may be chosen, and suggests a model' do
      expect(described_class.model_format?('acme/luna-mini')).to be(true)
      expect(described_class.model_format?('gpt-6-luna')).to be(true)
      expect(described_class.default_model_for('openrouter')).to eq('openai/gpt-6-luna')
    end
  end

  describe 'a chat with OpenRouter' do
    let(:provider) { described_class.new(account, provider: 'openrouter', model: 'acme/thinker') }

    before do
      stub_openrouter_models(openrouter_model('acme/thinker', efforts: %w[high medium low none], parameters: %w[tools]))
    end

    it 'sends the account key, the model and reasoning turned off' do
      openrouter_key
      request = stub_request(:post, chat_url)
                .with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' },
                      body: hash_including('model' => 'acme/thinker', 'reasoning' => { 'effort' => 'none' }))
                .to_return(status: 200, headers: { 'Content-Type' => 'application/json' },
                           body: { id: 'gen-1', model: 'acme/thinker',
                                   choices: [{ index: 0, message: { role: 'assistant', content: 'OK' }, finish_reason: 'stop' }],
                                   usage: { prompt_tokens: 5, completion_tokens: 1, total_tokens: 6 } }.to_json)

      expect(provider).to be_configured
      expect(provider.chat.ask('Oi').content).to eq('OK')
      expect(request).to have_been_made.once
    end

    it 'makes no call without the key or with it turned off' do
      expect(provider.chat).to be_nil

      openrouter_key(enabled: false)
      expect(described_class.new(account, provider: 'openrouter', model: 'acme/thinker').chat).to be_nil
      expect(a_request(:post, chat_url)).not_to have_been_made
    end
  end

  describe '#test_connection with OpenRouter' do
    let(:provider) { described_class.new(account, provider: 'openrouter', model: 'openai/gpt-6-luna') }

    it 'reads the key, which costs nothing, and says why it failed' do
      expect(provider.test_connection).to eq('provider_missing')

      openrouter_key
      stub_request(:get, 'https://openrouter.ai/api/v1/key').with(headers: { 'Authorization' => 'Bearer fixture-openrouter-key' })
                                                            .to_return(status: 200, body: { data: { label: 'fixture' } }.to_json)
      expect(described_class.new(account, provider: 'openrouter', model: 'openai/gpt-6-luna').test_connection).to be_nil

      stub_request(:get, 'https://openrouter.ai/api/v1/key').to_return(status: 401, body: '{}')
      expect(described_class.new(account, provider: 'openrouter', model: 'openai/gpt-6-luna').test_connection).to eq('unauthorized')
      expect(a_request(:post, chat_url)).not_to have_been_made
    end
  end
end
