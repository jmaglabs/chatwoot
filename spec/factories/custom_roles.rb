FactoryBot.define do
  factory :custom_role do
    account
    sequence(:name) { |n| "Role #{n}" }
    permissions { CustomRole::AGENT_PERMISSIONS }
  end
end
