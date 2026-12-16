json.partial! 'api/v1/accounts/crm/followup_flows/flow', flow: @flow
json.steps @flow.steps || []
json.active_runs_count @flow.active_runs.count
