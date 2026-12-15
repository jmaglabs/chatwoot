require 'rails_helper'

RSpec.describe SupportTriage::Provider do
  let(:account) { build(:account) }
  let(:chat) { instance_double(RubyLLM::Chat) }
  let(:context) { instance_double(RubyLLM::Context) }

  shared_examples 'an isolated native provider' do
    it 'uses only the selected provider key and model' do
      create(:installation_config, name: 'CRM_TRIAGE_PROVIDER', value: slug)
      create(:installation_config, name: key_setting, value: 'fixture-provider-key')
      create(:installation_config, name: model_setting, value: 'fixture-model')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-openai-other-key')
      config = RubyLLM::Configuration.new
      allow(RubyLLM).to receive(:context).and_yield(config).and_return(context)
      allow(context).to receive(:chat).with(model: 'fixture-model', provider: slug.to_sym, assume_model_exists: true).and_return(chat)

      expect(described_class.new(account).chat).to eq(chat)
      expect(config.public_send("#{slug}_api_key")).to eq('fixture-provider-key')
      expect(config.openai_api_key).to be_nil
    end
  end

  context 'when Anthropic is selected' do
    let(:slug) { 'anthropic' }
    let(:key_setting) { 'CRM_TRIAGE_ANTHROPIC_API_KEY' }
    let(:model_setting) { 'CRM_TRIAGE_ANTHROPIC_MODEL' }

    it_behaves_like 'an isolated native provider'
  end

  context 'when Gemini is selected' do
    let(:slug) { 'gemini' }
    let(:key_setting) { 'CRM_TRIAGE_GEMINI_API_KEY' }
    let(:model_setting) { 'CRM_TRIAGE_GEMINI_MODEL' }

    it_behaves_like 'an isolated native provider'
  end

  it 'does not fall back to a different vendor when the selected provider lacks a key' do
    create(:installation_config, name: 'CRM_TRIAGE_PROVIDER', value: 'gemini')
    create(:installation_config, name: 'CRM_TRIAGE_GEMINI_MODEL', value: 'fixture-model')
    create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-openai-other-key')

    expect(described_class.new(account).chat).to be_nil
  end
end
