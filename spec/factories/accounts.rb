# frozen_string_literal: true

FactoryBot.define do
  factory :account do
    sequence(:name) { |n| "Account #{n}" }
    status { 'active' }
    domain { 'test.com' }
    support_email { 'support@test.com' }

    # Account modules start as for new accounts in production
    # (ACCOUNT_LEVEL_FEATURE_DEFAULTS, which the test database does not load):
    # on, except the ones that start off (meta_capi).
    after(:build) { |account| account.enable_features(*AccountModules::DEFAULT_ON) }
  end
end
