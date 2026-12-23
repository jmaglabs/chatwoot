# frozen_string_literal: true

require 'rails_helper'

# The list is faked with WebMock: invented models, no call to OpenRouter.
RSpec.describe Crm::Ai::OpenrouterCatalog do
  let(:cache) { ActiveSupport::Cache::MemoryStore.new }

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  before { allow(Rails).to receive(:cache).and_return(cache) }

  it 'keeps only the chat models with a fixed price, priced per 1 million tokens' do
    stub_openrouter_models(
      openrouter_model('acme/luna-mini', efforts: %w[high medium low none], mandatory: false),
      openrouter_model('acme/sol-free', prompt: '0', completion: '0', inputs: %w[text], parameters: []),
      openrouter_model('acme/router', prompt: '-1', completion: '-1'),
      openrouter_model('acme/batch-only', endpoints: ['/api/v1/batches']),
      openrouter_model('acme/painter', outputs: %w[image]),
      openrouter_model('bad id', prompt: '0.000001'),
      openrouter_model('acme/no-price', prompt: nil)
    )

    models = described_class.models

    expect(models.map(&:id)).to eq(%w[acme/luna-mini acme/sol-free])
    expect(models.first.to_h).to include(id: 'acme/luna-mini', name: 'Fixture: acme/luna-mini', input_price: 0.1, output_price: 0.5,
                                         context_length: 128_000, images: true, tools: true, temperature: true,
                                         reasoning: true, efforts: %w[none low medium], mandatory: false)
    expect(models.second).to have_attributes(input_price: 0, output_price: 0, images: false, tools: false, reasoning: false, efforts: [])
  end

  it 'reads the list once and finds a model by its id' do
    request = stub_openrouter_models(openrouter_model('acme/luna-mini'))

    expect(described_class.find('acme/luna-mini')).to have_attributes(id: 'acme/luna-mini')
    expect(described_class.find('acme/other')).to be_nil
    expect(described_class.ids).to eq(['acme/luna-mini'])
    expect(request).to have_been_made.once
  end

  it 'keeps the last list read when OpenRouter does not answer' do
    stub_openrouter_models(openrouter_model('acme/luna-mini'))
    described_class.models
    cache.delete(described_class::CACHE_KEY)
    stub_openrouter_models(status: 503)

    expect(described_class.ids).to eq(['acme/luna-mini'])
  end

  it 'is empty for a minute when there is no list at all' do
    stub_request(:get, OpenrouterCatalogHelpers::OPENROUTER_MODELS_URL).to_timeout
    allow(Rails.logger).to receive(:warn)

    expect(described_class.models).to eq([])
    expect(Crm::Ai::Pricing.price_for('acme/luna-mini')).to eq(Crm::Ai::Pricing::UNKNOWN_MODEL_PRICE)
    expect(Rails.logger).to have_received(:warn).with('OpenRouter models list unavailable: Net::OpenTimeout').once
  end
end
