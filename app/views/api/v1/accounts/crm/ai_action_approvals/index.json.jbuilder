json.payload do
  json.array! @approvals do |approval|
    json.partial! 'api/v1/accounts/crm/ai_action_approvals/approval', formats: [:json], approval: approval
  end
end
json.meta do
  json.count @count
end
