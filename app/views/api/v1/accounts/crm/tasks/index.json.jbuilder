json.payload @tasks do |task|
  json.partial! 'api/v1/accounts/crm/tasks/task', task: task
end
json.meta do
  json.page @page
  json.per_page CrmTask::PER_PAGE
  json.stage_counts @stage_counts
end
