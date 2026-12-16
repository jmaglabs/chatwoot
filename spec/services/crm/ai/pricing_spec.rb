require 'rails_helper'

RSpec.describe Crm::Ai::Pricing do
  def override(value)
    create(:installation_config, name: described_class::CONFIG_KEY, value: value)
  end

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

  it 'applies Super Admin overrides for models and exchange rate' do
    override({ usd_brl: 5, models: { 'fixture-model' => { input: 1, output: 2 }, 'gpt-6-luna' => { input: 0, output: 0 } } }.to_json)

    expect(described_class.known?('fixture-model')).to be(true)
    expect(described_class.usd_brl).to eq(5)
    expect(described_class.cost_cents(model: 'fixture-model', input_tokens: 1_000_000, output_tokens: 1_000_000)).to eq(1_500)
    expect(described_class.cost_cents(model: 'gpt-6-luna', input_tokens: 1_000, output_tokens: 1_000)).to eq(0)
  end

  it 'ignores invalid overrides' do
    override('{not json')
    expect(described_class.usd_brl).to eq(described_class::USD_BRL)

    InstallationConfig.find_by!(name: described_class::CONFIG_KEY)
                      .update!(value: { usd_brl: -1, models: { 'gpt-6-luna' => { input: 'free', output: -2 } } }.to_json)
    expect(described_class.usd_brl).to eq(described_class::USD_BRL)
    expect(described_class.price_for('gpt-6-luna')).to eq([0.10, 0.50])
  end
end
