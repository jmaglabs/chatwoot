# frozen_string_literal: true

FactoryBot.define do
  factory :crm_lead_rule do
    account
    sequence(:name) { |n| "Regra #{n}" }
    condition_type { 'whatsapp_ad' }
    active { true }
  end

  factory :crm_lead_mark do
    account
    contact { association(:contact, account: account) }
    origin { 'manual' }
    marked_at { Time.current }
  end
end
