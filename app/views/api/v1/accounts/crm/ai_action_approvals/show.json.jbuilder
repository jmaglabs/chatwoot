json.payload do
  json.partial! 'api/v1/accounts/crm/ai_action_approvals/approval', formats: [:json], approval: @approval
end
