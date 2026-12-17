# frozen_string_literal: true

FactoryBot.define do
  factory :account do
    sequence(:name) { |n| "Account #{n}" }
    status { 'active' }
    domain { 'test.com' }
    support_email { 'support@test.com' }

    # Account modules start on, as for new accounts in production
    # (ACCOUNT_LEVEL_FEATURE_DEFAULTS, which the test database does not load).
    after(:build) { |account| account.enable_features(*AccountModules::NAMES) }
  end
end
