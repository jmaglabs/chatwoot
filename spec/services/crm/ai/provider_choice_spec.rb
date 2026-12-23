require 'rails_helper'

RSpec.describe Crm::Ai::ProviderChoice do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }

  def errors(provider, model)
    described_class.new(account, provider, model).errors
  end

  it 'asks for both the provider and the model' do
    expect(errors(nil, nil)).to eq(provider: :provider_blank, model: :model_blank)
  end

  it 'needs a key of that provider in the same account' do
    create(:crm_ai_provider_key, provider: 'anthropic')
    expect(errors('anthropic', 'claude-haiku-4-5')).to eq(provider: :provider_without_key)

    create(:crm_ai_provider_key, account: account, provider: 'anthropic')
    expect(errors('anthropic', 'claude-haiku-4-5')).to be_empty
  end

  it 'refuses an unknown provider and a model that is not a name or belongs to another provider' do
    create(:crm_ai_provider_key, account: account)

    expect(errors('mistral', 'gpt-6-luna')).to eq(provider: :provider_invalid)
    expect(errors('openai', 'bad model!')).to eq(model: :model_invalid)
    expect(errors('openai', 'claude-haiku-4-5')).to eq(model: :model_of_other_provider)
  end

  it 'takes an OpenRouter "maker/model" only with its one key turned on' do
    expect(errors('openrouter', 'acme/luna-mini')).to eq(provider: :provider_without_key)

    key = create(:crm_ai_voice_key, account: account, provider: 'openrouter', api_key: 'fixture-openrouter-key')
    expect(errors('openrouter', 'acme/luna-mini')).to be_empty
    expect(errors('openrouter', '~acme/luna-latest')).to be_empty
    expect(errors('openrouter', 'gpt-6-luna')).to eq(model: :model_invalid)
    expect(errors('openai', 'acme/luna-mini')).to include(model: :model_invalid)

    key.update!(enabled: false)
    expect(errors('openrouter', 'acme/luna-mini')).to eq(provider: :provider_without_key)
  end

  it 'accepts any model when the key has its own API address' do
    allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
    create(:crm_ai_provider_key, account: account, api_base_url: 'https://llm.example.com/v1')

    expect(errors('openai', 'claude-haiku-4-5')).to be_empty
  end
end
