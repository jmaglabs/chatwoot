require 'rails_helper'

RSpec.describe Captain::CsatUtilityAnalysisService do
  let(:account) { create(:account) }
  let(:service) { described_class.new(account: account, message: 'Test message', language: 'en', baseline: {}) }

  include_context 'with CRM AI account key encryption'

  before do
    create(:crm_ai_setting, :with_api_key, account: account)
    allow(Integrations::Openai::KeyValidator).to receive(:valid?).and_return(true)
  end

  describe '#perform' do
    before do
      allow(account).to receive(:feature_enabled?).and_call_original
      allow(account).to receive(:feature_enabled?).with('captain_tasks').and_return(true)
      allow(service).to receive(:make_api_call).and_return({
                                                             message: '{"classification":"LIKELY_UTILITY","optimized_message":"Utility-safe message"}'
                                                           })
    end

    it 'returns parsed payload and preserves raw message for usage metering' do
      result = service.perform

      expect(result[:classification]).to eq('LIKELY_UTILITY')
      expect(result[:optimized_message]).to eq('Utility-safe message')
      expect(result[:message]).to eq('{"classification":"LIKELY_UTILITY","optimized_message":"Utility-safe message"}')
    end

    it 'routes through the editor feature' do
      expect(service).to receive(:make_api_call).with(
        hash_including(feature: 'editor')
      ).and_return({ message: '{"classification":"LIKELY_UTILITY"}' })

      service.perform
    end
  end

  describe '#llm_credential' do
    context 'when account has an OpenAI hook key' do
      before do
        create(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'customer-own-key' })
      end

      it 'uses the account hook key' do
        expect(service.send(:llm_credential)).to eq(api_key: 'customer-own-key', source: :hook)
      end
    end

    context 'when account does not have an OpenAI hook key' do
      it "uses the account's AI settings key" do
        expect(service.send(:llm_credential)).to eq(source: :account)
      end
    end
  end
end
