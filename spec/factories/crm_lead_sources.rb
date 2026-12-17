# frozen_string_literal: true

FactoryBot.define do
  factory :crm_lead_source do
    account
    sequence(:name) { |n| "Formulário do site #{n}" }

    trait :active do
      active { true }
    end
  end

  factory :crm_lead_source_event do
    association :lead_source, factory: :crm_lead_source
    account { lead_source.account }
    status { :accepted }
  end
end
