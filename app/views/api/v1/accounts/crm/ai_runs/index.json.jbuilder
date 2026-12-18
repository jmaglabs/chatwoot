json.payload do
  json.array! @runs, partial: 'api/v1/accounts/crm/ai_runs/run', as: :run, locals: { deliveries: @deliveries }
end
json.meta do
  json.current_page @page
  json.next_page @next_page
end
