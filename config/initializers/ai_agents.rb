# frozen_string_literal: true

require 'agents'

# No instance-wide key: AI keys are per account (Configurações > Inteligência artificial).
Rails.application.config.after_initialize do
  Agents.configure do |config|
    config.default_model = LlmConstants::DEFAULT_MODEL
    config.openai_protocol = :chat_completions
    config.model_registry_file = Rails.root.join('config/llm_models.json').to_s
    config.debug = false
  end
rescue StandardError => e
  Rails.logger.error "Failed to configure AI Agents SDK: #{e.message}"
end
