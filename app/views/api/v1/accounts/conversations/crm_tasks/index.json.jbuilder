json.payload @tasks do |task|
  json.partial! 'api/v1/accounts/crm/tasks/task', task: task
  json.funnel task.funnel.push_event_data
  json.stage task.stage.push_event_data
end
json.funnels @funnels do |funnel|
  json.id funnel.id
  json.name funnel.name
  json.stages funnel.stages do |stage|
    json.partial! 'api/v1/accounts/crm/stages/stage', stage: stage
  end
end
