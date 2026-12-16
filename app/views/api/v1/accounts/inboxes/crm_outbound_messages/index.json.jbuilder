json.payload @outbound_messages do |row|
  json.id row.id
  json.status row.status
  json.content row.content
  json.bubble_index row.bubble_index
  json.source_type row.source_type
  json.source_id row.source_id
  json.conversation_id row.conversation&.display_id
  json.scheduled_at row.scheduled_at&.iso8601
  json.sent_at row.sent_at&.iso8601
  json.error_code row.error_code
  json.created_at row.created_at&.iso8601
end
json.meta do
  json.current_page @page
  json.next_page @next_page
end
