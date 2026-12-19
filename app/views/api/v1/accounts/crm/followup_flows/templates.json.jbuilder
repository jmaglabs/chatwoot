json.payload @templates do |template|
  json.id template.id
  json.name template.name
  json.description template.description
  json.trigger_type template.trigger_type
  json.messages_count template.messages_count
  json.duration template.duration
  json.beyond_a_day template.beyond_a_day?
end
