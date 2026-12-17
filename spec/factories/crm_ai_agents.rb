# frozen_string_literal: true

FactoryBot.define do
  factory :crm_ai_agent do
    account
    sequence(:name) { |n| "Assistente #{n}" }
    instructions { 'Seja cordial.' }
    knowledge { 'Abrimos das 9h às 18h.' }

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
