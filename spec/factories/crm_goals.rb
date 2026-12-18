# frozen_string_literal: true

FactoryBot.define do
  factory :crm_goal do
    account
    metric { 'won_count' }
    period_start { Date.new(2026, 12, 1) }
    target { 10 }
  end
end
