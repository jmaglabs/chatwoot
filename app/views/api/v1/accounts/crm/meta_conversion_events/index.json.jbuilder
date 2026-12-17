json.payload @events do |event|
  json.partial! 'api/v1/accounts/crm/meta_conversion_events/event', event: event
end
json.meta do
  json.total @total
  json.page @page
  json.per_page @per_page
end
