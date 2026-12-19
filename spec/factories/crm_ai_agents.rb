# frozen_string_literal: true

FactoryBot.define do
  factory :crm_ai_agent do
    account
    sequence(:name) { |n| "Assistente #{n}" }
    instructions { 'Seja cordial.' }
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
  end

  # agent: takes care of the only subject. Neither the provider key nor the calls exist here.
  factory :crm_ai_router do
    transient { agent { nil } }
    account { agent&.account || association(:account) }
    sequence(:name) { |n| "Roteador #{n}" }
    provider { 'openai' }
    model { 'gpt-6-luna' }

    after(:build) do |router, context|
      next if context.agent.nil?

      router.intents.build(crm_ai_agent: context.agent, name: 'Financeiro', description: 'Boletos e pagamentos')
    end

    to_create do |router|
      router.valid?
      errors = router.errors.reject { |error| error.attribute == :provider && error.message == CrmAiRouter.error_text(:provider_without_key) }
      raise ActiveRecord::RecordInvalid, router if errors.any?

      router.save!(validate: false)
    end
  end

  factory :crm_ai_handoff do
    account
    conversation { association :conversation, account: account }
    reason { 'requested_by_ai' }
    status { 'open' }
  end
end
