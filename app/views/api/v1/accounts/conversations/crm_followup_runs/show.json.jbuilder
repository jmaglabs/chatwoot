json.partial! 'api/v1/accounts/crm/followup_flows/run', run: @run
json.next_step do
  json.partial! 'api/v1/accounts/crm/followup_flows/next_step', next_step: Crm::Followups::NextStep.for_runs([@run])[@run.id]
end
