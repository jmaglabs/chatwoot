# frozen_string_literal: true

# A made-up login: tests never use a real one.
FactoryBot.define do
  factory :google_business_connection do
    account

    trait :connected do
      refresh_token { 'fake-refresh-token' }
      token_status { 'ok' }
      connected_at { Time.current }
    end
  end

  factory :google_business_profile do
    google_business_connection { association :google_business_connection, :connected }
    account { google_business_connection.account }
    google_account_name { 'accounts/1' }
    sequence(:location_name) { |number| "locations/#{9000 + number}" }
    title { 'Loja de Teste' }
  end
end
