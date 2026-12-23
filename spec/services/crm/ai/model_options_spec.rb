# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Ai::ModelOptions do
  def options(provider, model)
    described_class.new(provider: provider, model: model, standard_openai: true)
  end

  it 'knows which models see photos and hear audios' do
    expect(options('openai', 'gpt-6-luna')).to have_attributes(sees_images?: true, hears_audio?: true)
    expect(options('anthropic', 'claude-haiku-5-5')).to have_attributes(sees_images?: true, hears_audio?: false)
    expect(options('gemini', 'gemini-2.5-flash')).to have_attributes(sees_images?: true, hears_audio?: true)
    expect(options('openai', 'gpt-3.5-turbo').sees_images?).to be(false)
    expect(options('gemini', 'gemini-9-fixture')).to have_attributes(sees_images?: nil, hears_audio?: nil)
  end

  context 'with OpenRouter, by its list of models' do
    let(:catalog) do
      [Crm::Ai::OpenrouterCatalog::Model.new(id: 'acme/thinker', name: 'Thinker', input_price: 1, output_price: 2, context_length: 1,
                                             images: true, audio: false, tools: true, temperature: false, reasoning: true,
                                             efforts: %w[none low medium], mandatory: false),
       Crm::Ai::OpenrouterCatalog::Model.new(id: 'acme/must-think', name: 'Must', input_price: 1, output_price: 2, context_length: 1,
                                             images: false, audio: false, tools: true, temperature: true, reasoning: true,
                                             efforts: %w[none low medium], mandatory: true),
       Crm::Ai::OpenrouterCatalog::Model.new(id: 'acme/plain', name: 'Plain', input_price: 1, output_price: 2, context_length: 1,
                                             images: false, audio: false, tools: true, temperature: true, reasoning: false,
                                             efforts: [], mandatory: false)]
    end

    before { allow(Crm::Ai::OpenrouterCatalog).to receive(:find) { |id| catalog.find { |model| model.id == id } } }

    it 'turns reasoning off when it can, else asks the lowest effort and leaves room for it' do
      thinker = options('openrouter', 'acme/thinker')
      expect(thinker.output_limit(20)).to eq(20)
      expect(thinker.reasoning_tokens).to eq(0)

      must = options('openrouter', 'acme/must-think')
      expect(must.output_limit(20)).to eq(20 + described_class::REASONING_TOKENS)

      llm = instance_double(RubyLLM::Chat)
      allow(llm).to receive(:with_provider_options).and_return(llm)
      thinker.apply_to(llm)
      must.apply_to(llm)
      expect(llm).to have_received(:with_provider_options).with(reasoning: { effort: 'none' })
      expect(llm).to have_received(:with_provider_options).with(reasoning: { effort: 'low' })
    end

    it 'sends nothing of reasoning to a model that does not reason' do
      llm = instance_double(RubyLLM::Chat)
      allow(llm).to receive(:with_provider_options).and_return(llm)
      plain = options('openrouter', 'acme/plain')
      expect(plain.output_limit(20)).to eq(20)
      expect(plain.apply_to(llm)).to eq(llm)
      expect(options('openrouter', 'acme/gone').output_limit(20)).to eq(20 + described_class::REASONING_TOKENS)
    end

    it 'sends the temperature only to a model that takes it, and knows who sees photos' do
      expect(options('openrouter', 'acme/thinker').temperature(0.3)).to be_nil
      expect(options('openrouter', 'acme/plain').temperature(0.3)).to eq(0.3)
      expect(options('openrouter', 'acme/gone').temperature(0.3)).to be_nil
      expect(options('openrouter', 'acme/thinker')).to have_attributes(sees_images?: true, hears_audio?: true)
      expect(options('openrouter', 'acme/plain').sees_images?).to be(false)
      expect(options('openrouter', 'acme/gone').sees_images?).to be_nil
      expect(described_class.models_without('image', 'openrouter')).to eq([])
    end
  end

  it 'lists for the screens what refuses each one' do
    expect(described_class.models_without('image', 'openai')).to include('gpt-3.5-turbo')
    expect(described_class.models_without('audio', 'openai')).to eq([])
    expect(%w[openai anthropic gemini].index_with { |provider| described_class.takes_audio?(provider) })
      .to eq('openai' => true, 'anthropic' => false, 'gemini' => true)
  end

  it 'never refuses a photo in the models of our price list' do
    %w[openai anthropic gemini].each do |provider|
      expect(Crm::Ai::Pricing.models_for(provider) & described_class.models_without('image', provider)).to eq([])
    end
  end

  it 'gives a thinking Gemini room to answer, so a low limit does not come back empty' do
    thinking = options('gemini', 'gemini-2.5-flash')
    expect(thinking.output_limit(20)).to eq(20 + described_class::REASONING_TOKENS)
    expect(thinking.reasoning_tokens).to eq(described_class::REASONING_TOKENS)
    expect(thinking).to have_attributes(protocol: nil, effort: nil)

    expect(options('gemini', 'gemini-9-fixture').output_limit(20)).to eq(20 + described_class::REASONING_TOKENS)
    expect(options('gemini', 'gemini-2.5-flash-preview-tts')).to have_attributes(reasoning_tokens: 0)
    expect(options('gemini', 'gemini-2.5-flash-preview-tts').output_limit(20)).to eq(20)
    expect(options('anthropic', 'claude-haiku-5-5').output_limit(20)).to eq(20)
  end
end
