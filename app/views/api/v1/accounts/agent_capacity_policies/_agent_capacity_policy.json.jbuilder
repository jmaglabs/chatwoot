json.id agent_capacity_policy.id
json.account_id agent_capacity_policy.account_id
json.name agent_capacity_policy.name
json.description agent_capacity_policy.description
json.exclusion_rules do
  json.excluded_labels agent_capacity_policy.excluded_labels
  json.exclude_older_than_hours agent_capacity_policy.exclude_older_than_hours
end
json.assigned_agent_count agent_capacity_policy.account_users.size
json.inbox_capacity_limits agent_capacity_policy.inbox_capacity_limits do |limit|
  json.partial! 'api/v1/accounts/agent_capacity_policies/inbox_limit', inbox_limit: limit
end
json.created_at agent_capacity_policy.created_at.to_i
json.updated_at agent_capacity_policy.updated_at.to_i
