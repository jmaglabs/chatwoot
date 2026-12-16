json.payload @flows do |flow|
  json.partial! 'api/v1/accounts/crm/followup_flows/flow', flow: flow
  json.active_runs_count @active_run_counts[flow.id] || 0
end
