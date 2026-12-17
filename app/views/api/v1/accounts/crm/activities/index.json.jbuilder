json.meta do
  json.group @feed.group
  json.page @feed.page
  json.per_page Crm::ActivityFeed::PER_PAGE
  json.max_page Crm::ActivityFeed::MAX_PAGE
  json.has_more @feed.more?
end
json.payload @feed.page_events do |event|
  json.id event.key
  json.kind event.kind
  json.group event.group
  json.at event.at.iso8601
  json.actor_id event.actor&.id
  json.actor_name event.actor&.name
  json.data event.data
end
