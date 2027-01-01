json.id approval.id
json.status approval.status
json.label approval.label
json.arguments approval.arguments
json.agent_name approval.crm_ai_agent&.name
json.conversation_display_id approval.conversation.display_id
json.http_status approval.http_status
json.created_at approval.created_at.iso8601
json.expires_at((approval.created_at + CrmAiActionApproval::TTL).iso8601)
