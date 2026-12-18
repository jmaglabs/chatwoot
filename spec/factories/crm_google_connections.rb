# frozen_string_literal: true

# A made-up login: tests never use a real one.
FactoryBot.define do
  factory :crm_google_connection do
    account

    trait :connected do
      refresh_token { 'fake-refresh-token' }
      token_status { 'ok' }
      connected_at { Time.current }
    end
  end
end
