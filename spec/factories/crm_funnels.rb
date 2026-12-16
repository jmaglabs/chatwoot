# frozen_string_literal: true

FactoryBot.define do
  factory :crm_funnel do
    account
    sequence(:name) { |n| "Funil #{n}" }
    template { 'blank' }

    # Two open stages, then won and lost.
    trait :with_stages do
      after(:create) do |funnel|
        create(:crm_funnel_stage, funnel: funnel, name: 'Novo', position: 0)
        create(:crm_funnel_stage, funnel: funnel, name: 'Em andamento', position: 1)
        create(:crm_funnel_stage, :won, funnel: funnel, name: 'Ganho', position: 2)
        create(:crm_funnel_stage, :lost, funnel: funnel, name: 'Perdido', position: 3)
        funnel.stages.reset
      end
    end
  end

  factory :crm_funnel_stage do
    association :funnel, factory: :crm_funnel
    account { funnel.account }
    sequence(:name) { |n| "Etapa #{n}" }
    kind { 'open' }

    trait :won do
      kind { 'won' }
    end

    trait :lost do
      kind { 'lost' }
    end
  end

  factory :crm_funnel_member do
    association :funnel, factory: :crm_funnel
    account { funnel.account }
    user { create(:user, account: funnel.account) }
  end

  factory :crm_funnel_inbox do
    association :funnel, factory: :crm_funnel
    account { funnel.account }
    inbox { create(:inbox, account: funnel.account) }
  end

  factory :crm_task do
    association :funnel, factory: :crm_funnel
    account { funnel.account }
    stage { funnel.stages.first || create(:crm_funnel_stage, funnel: funnel) }
    sequence(:title) { |n| "Tarefa #{n}" }
  end
end
