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
end
