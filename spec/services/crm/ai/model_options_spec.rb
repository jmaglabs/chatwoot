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
