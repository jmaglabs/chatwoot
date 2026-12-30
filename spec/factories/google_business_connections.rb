# frozen_string_literal: true

# A made-up login: tests never use a real one.
FactoryBot.define do
  factory :google_business_connection do
    account

    trait :connected do
      refresh_token { 'fake-refresh-token' }
      token_status { 'ok' }
      connected_at { Time.current }
      profiles_checked_at { Time.current }
      sequence(:google_account_name) { |number| "accounts/#{7000 + number}" }
      google_account_title { 'Pessoa Exemplo' }
    end
  end

  factory :google_business_profile do
    google_business_connection { association :google_business_connection, :connected }
    account { google_business_connection.account }
    google_account_name { 'accounts/1' }
    sequence(:location_name) { |number| "locations/#{9000 + number}" }
    title { 'Loja de Teste' }
  end

  factory :google_business_review do
    google_business_profile
    account { google_business_profile.account }
    sequence(:external_id) { |number| "review-#{number}" }
    reviewer_name { 'Pessoa Fictícia' }
    rating { 5 }
    comment { 'Texto de teste' }
    reviewed_at { 1.day.ago }
    review_updated_at { reviewed_at }
    synced_at { 1.minute.ago }

    trait :replied do
      reply_text { 'Obrigado!' }
      replied_at { 1.hour.ago }
      reply_state { 'approved' }
    end
  end

  factory :google_business_review_suggestion do
    google_business_review
    account { google_business_review.account }
    status { 'waiting' }
    category { 'positive' }
    text { 'Resposta de teste da IA' }
  end
end
