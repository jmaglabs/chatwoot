require 'rails_helper'

RSpec.describe Crm::Ai::Pricing do
  it 'has prices for the three providers' do
    %w[openai anthropic gemini].each do |provider|
      expect(described_class.models_for(provider)).not_to be_empty
    end
    expect(described_class.models_for('custom')).to eq([])
  end

  it 'converts tokens into BRL cents with six decimals' do
    # gpt-6-luna: USD 0.10 in / 0.50 out per 1M tokens, USD 1 = BRL 6.
    cost = described_class.cost_cents(model: 'gpt-6-luna', input_tokens: 1_200, output_tokens: 300)

    expect(cost).to eq(BigDecimal('0.162'))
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

  it 'ignores the old instance price setting: prices come only from the table' do
    create(:installation_config, name: 'CRM_AI_PRICING', value: { usd_brl: 5, models: { 'gpt-6-luna' => { input: 0, output: 0 } } }.to_json)

    expect(described_class.usd_brl).to eq(described_class::USD_BRL)
    expect(described_class.price_for('gpt-6-luna')).to eq([0.10, 0.50])
  end
end
