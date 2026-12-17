require 'ruby_llm'

module Llm::Config
  DEFAULT_MODEL = 'gpt-6-luna'.freeze

  class << self
    def initialized?
      @initialized ||= false
    end

    def initialize!
      return if @initialized

      configure_ruby_llm
      @initialized = true
    end

    def reset!
      @initialized = false
    end

    def with_api_key(api_key, api_base: nil)
      initialize!
      context = RubyLLM.context do |config|
        config.openai_api_key = api_key
        config.openai_api_base = api_base
      end

      yield context
    end

    private

    # No key here: each call brings the key of its account (or of the account's
    # OpenAI integration) through a RubyLLM context.
    def configure_ruby_llm
      RubyLLM.configure do |config|
        config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
        config.openai_protocol = :chat_completions
        config.logger = Rails.logger
      end
    end
  end
end
