# frozen_string_literal: true

FactoryBot.define do
  # `token` is only on the record just created, as in the app.
  factory :crm_ai_mcp_access do
    account
    created_by { association :user, account: account, role: :administrator }
    name { 'Claude' }
  end
end
