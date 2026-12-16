FactoryBot.define do
  factory :agent_capacity_policy do
    account
    sequence(:name) { |n| "Capacidade #{n}" }
    description { 'Política de capacidade de teste' }
    exclusion_rules { {} }
  end

  factory :inbox_capacity_limit do
    agent_capacity_policy
    inbox { association :inbox, account: agent_capacity_policy.account }
    conversation_limit { 5 }
  end
end
