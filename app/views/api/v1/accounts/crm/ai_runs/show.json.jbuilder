json.payload do
  json.partial! 'api/v1/accounts/crm/ai_runs/run', run: @run, deliveries: @deliveries
  json.steps @run.steps
end
