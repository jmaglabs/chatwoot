# Newest first: each one is compared with the version before it.
json.payload @versions.each_with_index.to_a do |(version, index)|
  previous = @versions[index + 1]
  json.partial! 'api/v1/accounts/crm/ai_agent_versions/version', version: version
  json.changed_fields previous ? version.changes_from(previous) : []
end
