ready_providers = Crm::Ai::AccountProvider.ready_providers(Current.account)
json.payload @routers do |router|
  json.partial! 'api/v1/accounts/crm/ai_routers/router', router: router, ready_providers: ready_providers
end
