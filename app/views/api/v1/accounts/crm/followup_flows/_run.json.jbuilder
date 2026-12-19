current_step = run.active? ? run.current_step : nil
json.id run.id
json.flow_id run.flow_id
json.flow_name run.flow&.name
json.status run.status
json.start_reason run.start_reason
json.end_reason run.end_reason
json.current_step_id run.active? ? run.cursor_step_id : nil
json.current_step_type current_step.is_a?(Hash) ? current_step['type'] : nil
json.wake_at run.wake_at&.iso8601
json.paused_at run.paused_at&.iso8601
json.started_by do
  if run.started_by
    json.id run.started_by.id
    json.name run.started_by.name
  else
    json.nil!
  end
end
json.created_at run.created_at&.iso8601
json.ended_at run.ended_at&.iso8601
