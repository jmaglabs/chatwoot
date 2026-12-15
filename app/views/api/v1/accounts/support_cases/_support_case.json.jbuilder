json.extract! support_case, :id, :title, :details, :resolution, :created_at, :resolved_at
json.conversation_id support_case.conversation.display_id
json.pilot_origin support_case.source_message_id?
