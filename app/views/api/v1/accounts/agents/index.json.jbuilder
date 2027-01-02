json.array! @agents do |agent|
  json.partial! 'api/v1/accounts/agents/agent', formats: [:json], agent: agent
end
