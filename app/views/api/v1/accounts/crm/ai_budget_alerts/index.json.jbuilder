json.payload @alerts do |alert|
  json.partial! 'api/v1/accounts/crm/ai_budget_alerts/alert', alert: alert
end
