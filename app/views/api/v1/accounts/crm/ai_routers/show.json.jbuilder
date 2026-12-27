readiness = Crm::Ai::Readiness.new(Current.account)
json.payload do
  json.partial! 'api/v1/accounts/crm/ai_routers/router', router: @router, readiness: readiness
end
