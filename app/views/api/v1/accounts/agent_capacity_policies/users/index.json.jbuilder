json.array! @account_users do |account_user|
  json.partial! 'api/v1/accounts/agent_capacity_policies/user', account_user: account_user
end
