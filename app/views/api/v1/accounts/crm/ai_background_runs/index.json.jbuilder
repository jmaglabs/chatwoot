json.payload @rows do |row|
  json.call(row, :key, :grouped, :kind, :status, :duration_seconds, :items_processed, :items_created, :calls, :failed_calls,
            :input_tokens, :output_tokens, :cost_cents, :error_code, :skip_reason, :details)
  json.stopped row[:stopped]
  json.failed row[:failed].to_i
  json.failure_code row[:failure_code]
  json.without_score row[:without_score] || {}
  json.day row[:day] if row[:day]
  json.started_at row[:started_at]&.iso8601
  json.finished_at row[:finished_at]&.iso8601
end
json.meta do
  json.kinds @activity.kinds
  json.timezone @activity.timezone
end
