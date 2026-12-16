json.partial! 'api/v1/accounts/crm/tasks/task', task: @task
json.stage_changes @task.stage_changes.includes(:from_stage, :to_stage, :user) do |change|
  json.merge! change.push_event_data
end
