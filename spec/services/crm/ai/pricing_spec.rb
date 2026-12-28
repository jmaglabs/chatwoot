require 'rails_helper'

RSpec.describe Crm::Ai::Pricing do
  it 'has prices for the three providers' do
    %w[openai anthropic gemini].each do |provider|
      expect(described_class.models_for(provider)).not_to be_empty
    end
    expect(described_class.models_for('custom')).to eq([])
  end

  context 'with OpenRouter' do
    around do |example|
      WebMock.disable_net_connect!
      example.run
    ensure
      WebMock.disable_net_connect!(allow_localhost: true)
    end

    before { stub_openrouter_models(openrouter_model('acme/luna-mini'), openrouter_model('acme/sol', prompt: '0.000003', completion: '0.000015')) }

    it 'prices a "maker/model" by the list of OpenRouter' do
      expect(described_class.models_for('openrouter')).to eq(%w[acme/luna-mini acme/sol])
      expect(described_class.price_for('acme/sol')).to eq([3, 15])
      expect(described_class.known?('acme/luna-mini')).to be(true)
      expect(described_class.cost_cents(model: 'acme/luna-mini', input_tokens: 1_200, output_tokens: 300)).to eq(BigDecimal('0.027'))
    end

    it 'prices a model out of the list as the most expensive, and the transcription by the minute' do
      expect(described_class.price_for('acme/gone')).to eq(described_class::UNKNOWN_MODEL_PRICE)
      expect(described_class.known?('acme/gone')).to be(false)
      expect(described_class.provider_of('acme/gone')).to eq('openrouter')
      expect(described_class.audio_cost_cents(model: 'openai/gpt-transcribe', seconds: 60, input_tokens: 0, output_tokens: 0))
        .to eq(BigDecimal('0.45'))
    end
  end

  it 'converts tokens into US dollar cents with six decimals' do
    # gpt-6-luna: USD 0.10 in / 0.50 out per 1M tokens.
    cost = described_class.cost_cents(model: 'gpt-6-luna', input_tokens: 1_200, output_tokens: 300)

    expect(cost).to eq(BigDecimal('0.027'))
    expect(described_class.cost_cents(model: 'gpt-6-luna', input_tokens: 0, output_tokens: 0)).to eq(0)
  end

  it 'uses the base price for dated model ids' do
    expect(described_class.price_for('claude-haiku-4-5-20251001')).to eq(described_class.price_for('claude-haiku-4-5'))
    expect(described_class.known?('claude-haiku-4-5-20251001')).to be(true)
  end

  it 'tells the provider of a model, also for dated ids, and nil when it is not in the list' do
    expect(described_class.provider_of('gpt-6-sol')).to eq('openai')
    expect(described_class.provider_of('claude-haiku-4-5-20251001')).to eq('anthropic')
    expect(described_class.provider_of('gemini-3.5-flash-lite')).to eq('gemini')
    expect([described_class.provider_of('fixture-model'), described_class.provider_of(nil)]).to eq([nil, nil])
  end

  it 'prices unknown models at the conservative default' do
    expect(described_class.known?('fixture-model')).to be(false)
    expect(described_class.price_for('fixture-model')).to eq(described_class::UNKNOWN_MODEL_PRICE)
    expect(described_class.price_for('gpt-6-luna-preview')).to eq(described_class::UNKNOWN_MODEL_PRICE)
  end

  it 'never prices a known model above the unknown default' do
    input_max, output_max = described_class::UNKNOWN_MODEL_PRICE
    described_class::MODELS.values.reduce(:merge).each_value do |input, output|
      expect(input).to be <= input_max
      expect(output).to be <= output_max
    end
  end

  describe 'the prices Google announced for 2027' do
    let(:models) { %w[gemini-3.8-flash gemini-3.7-flash gemini-3.6-flash gemini-2.5-pro] }

    it 'keeps the price of 2026 until the last second of the year' do
      travel_to(Time.utc(2026, 12, 31, 23, 59, 59)) do
        expect(models.map { |model| described_class.price_for(model) }.uniq).to eq([[0.75, 3.75]])
        expect(described_class.cost_cents(model: 'gemini-3.8-flash', input_tokens: 6_000, output_tokens: 100, cache_read_tokens: 4_000))
          .to eq(BigDecimal('0.2175'))
      end
    end

    it 'uses the new one from January 1st on, for the cache too, and changes no other model' do
      travel_to(Time.utc(2027, 1, 1)) do
        expect(models.map { |model| described_class.price_for(model) }.uniq).to eq([[1.50, 7.50]])
        costs = models.map { |model| described_class.cost_cents(model: model, input_tokens: 6_000, output_tokens: 100, cache_read_tokens: 4_000) }
        expect(costs.uniq).to eq([BigDecimal('0.435')])
        expect(described_class.price_for('gemini-3.5-flash-lite')).to eq([0.30, 2.50])
        expect(described_class.price_for('gemini-3.1-flash-lite')).to eq([0.25, 1.50])
        expect(described_class.price_for('gpt-6-luna')).to eq([0.10, 0.50])
      end
    end
  end

  it 'ignores the old instance price setting: prices come only from the table' do
    create(:installation_config, name: 'CRM_AI_PRICING', value: { models: { 'gpt-6-luna' => { input: 0, output: 0 } } }.to_json)

    expect(described_class.price_for('gpt-6-luna')).to eq([0.10, 0.50])
  end
end
