json.payload @funnels do |funnel|
  json.partial! 'api/v1/accounts/crm/funnels/funnel', funnel: funnel
  json.tasks_count @task_counts[funnel.id] || 0
  json.open_tasks_count @open_task_counts[funnel.id] || 0
end
