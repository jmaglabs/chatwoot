json.extract! support_case, :id, :title, :details, :resolution, :status, :created_at, :acknowledged_at, :resolved_at
json.conversation_id support_case.conversation.display_id
json.pilot_origin support_case.source_message_id?
json.contact_name support_case.conversation.contact&.name
json.inbox_name support_case.conversation.inbox&.name
json.acknowledged_by_name support_case.acknowledged_by&.name
json.resolved_by_name support_case.resolved_by&.name
