require 'rails_helper'

RSpec.describe Llm::Config do
  describe '.configure_ruby_llm' do
    it 'sets no instance-wide key or address, even when old instance values exist' do
      original_key = RubyLLM.config.openai_api_key
      original_base = RubyLLM.config.openai_api_base
      RubyLLM.configure do |config|
        config.openai_api_key = nil
        config.openai_api_base = nil
      end
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-instance-key')
      create(:installation_config, name: 'CAPTAIN_OPEN_AI_ENDPOINT', value: 'https://example.test/')

      described_class.send(:configure_ruby_llm)

      expect(RubyLLM.config.openai_api_key).to be_nil
      expect(RubyLLM.config.openai_api_base).to be_nil
    ensure
      RubyLLM.configure do |config|
        config.openai_api_key = original_key
        config.openai_api_base = original_base
      end
    end
  end
end
