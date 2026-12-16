json.payload @usages do |usage|
  json.id usage.id
  json.feature usage.feature
  json.status usage.status
  json.error_code usage.error_code
  json.provider usage.provider
  json.model usage.model
  json.input_tokens usage.input_tokens
  json.output_tokens usage.output_tokens
  json.cost_cents usage.cost_cents.to_f
  json.latency_ms usage.latency_ms
  json.source_type usage.source_type
  json.source_id usage.source_id
  json.conversation_id usage.conversation&.display_id
  json.created_at usage.created_at&.iso8601
end
json.meta do
  json.current_page @page
  json.next_page @next_page
end
