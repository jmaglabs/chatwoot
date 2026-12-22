json.array! @co_assignees do |user|
  json.partial! 'api/v1/models/agent', format: :json, resource: user
end
