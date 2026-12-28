json.partial! 'api/v1/accounts/crm/followup_flows/flow', flow: @flow
json.steps @flow.graph.to_h
json.active_runs_count @flow.active_runs.count
