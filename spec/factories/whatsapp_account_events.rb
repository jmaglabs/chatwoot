# frozen_string_literal: true

FactoryBot.define do
  factory :whatsapp_marketing_preference do
    contact
    phone_number_id { '1001' }
    opted_out { true }
    changed_at { Time.current }

    after(:build) { |preference| preference.account ||= preference.contact.account }
  end

  factory :whatsapp_account_notice do
    account
    business_account_id { 'waba-1' }
    subject { 'account:block' }
    kind { 'account_blocked' }
    state { 'DISABLE' }
    occurred_at { Time.current }
  end
end
