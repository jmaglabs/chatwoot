# frozen_string_literal: true

FactoryBot.define do
  factory :crm_ai_setting do
    account
    enabled { false }
    monthly_budget_cents { nil }
    alert_threshold_percent { 80 }

    trait :active do
      enabled { true }
      monthly_budget_cents { 10_000 }
    end

    # The account has an OpenAI key and uses it as its main AI.
    # Needs the 'with CRM AI account key encryption' shared context.
    trait :with_api_key do
      after(:create) do |setting|
        key = create(:crm_ai_provider_key, account: setting.account)
        setting.reload.update!(ai_chain: [{ provider: 'openai', key_id: key.id, model: 'gpt-6-luna' }])
      end
    end

    # Needs the 'with CRM AI account key encryption' shared context.
    trait :with_openrouter_key do
      openrouter_api_key { 'fixture-openrouter-key' }
    end
  end

  # Needs the 'with CRM AI account key encryption' shared context.
  factory :crm_ai_provider_key do
    account
    provider { 'openai' }
    api_key { 'fixture-provider-key' }
  end

  # Needs the 'with CRM AI account key encryption' shared context.
  factory :crm_ai_web_search_key do
    account
    provider { 'tavily' }
    api_key { 'fixture-web-search-key' }
    enabled { true }
  end

  # Needs the 'with CRM AI account key encryption' shared context.
  factory :crm_ai_voice_key do
    account
    provider { 'elevenlabs' }
    api_key { 'fixture-voice-key' }
    enabled { true }
  end

  factory :crm_ai_usage do
    account
    add_attribute(:feature) { 'agent' }
    status { 'ok' }
    provider { 'openai' }
    model { 'gpt-6-luna' }
    input_tokens { 1_000 }
    output_tokens { 200 }
    cost_cents { 0.12 }
    latency_ms { 500 }
  end

  factory :crm_ai_background_run do
    account
    kind { 'self_learning' }
    status { 'ok' }
    started_at { 10.minutes.ago }
    finished_at { 9.minutes.ago }
    items_processed { 4 }
    items_created { 1 }
  end

  factory :crm_ai_run do
    conversation
    account { conversation.account }
    kind { 'message' }
    sequence(:source_id)
    outcome { 'replied' }
  end
end
