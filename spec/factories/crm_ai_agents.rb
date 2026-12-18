# frozen_string_literal: true

FactoryBot.define do
  factory :crm_ai_agent do
    account
    sequence(:name) { |n| "Assistente #{n}" }
    instructions { 'Seja cordial.' }
    knowledge { 'Abrimos das 9h às 18h.' }
    provider { 'openai' }
    model { 'gpt-6-luna' }

    # Most specs do not call the provider, so the account may have no key here
    # (as after a key is removed). Any other validation error still fails.
    to_create do |agent|
      agent.valid?
      errors = agent.errors.reject { |error| error.attribute == :provider && error.message == CrmAiAgent.error_text(:provider_without_key) }
      raise ActiveRecord::RecordInvalid, agent if errors.any?

      agent.save!(validate: false)
    end

    trait :triage do
      role { 'triage' }
    end
  end

  factory :crm_ai_handoff do
    account
    conversation { association :conversation, account: account }
    reason { 'requested_by_ai' }
    status { 'open' }
  end
end
