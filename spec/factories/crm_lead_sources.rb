# frozen_string_literal: true

FactoryBot.define do
  factory :crm_lead_source do
    account
    sequence(:name) { |n| "Formulário do site #{n}" }

    trait :active do
      active { true }
    end

    # A source created before the form fields: any of name, e-mail or phone
    # is enough (new sources always ask for a name and an e-mail or a phone).
    trait :legacy do
      after(:create) { |source| source.update_columns(require_contact_identity: false) } # rubocop:disable Rails/SkipsModelValidations
    end
  end

  factory :crm_lead_source_event do
    association :lead_source, factory: :crm_lead_source
    account { lead_source.account }
    status { :accepted }
  end
end
