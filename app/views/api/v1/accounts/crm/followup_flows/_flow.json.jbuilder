json.id flow.id
json.name flow.name
json.description flow.description
json.trigger_type flow.trigger_type
json.trigger_config flow.trigger_config || {}
json.stop_on_reply flow.stop_on_reply
json.active flow.active
json.activated_at flow.activated_at&.iso8601
json.steps_count flow.graph.size
json.legacy_case_step flow.legacy_case_step?
json.runs_count flow.runs_count
json.created_by do
  if flow.created_by
    json.id flow.created_by.id
    json.name flow.created_by.name
  else
    json.nil!
  end
end
json.created_at flow.created_at&.iso8601
json.updated_at flow.updated_at&.iso8601
