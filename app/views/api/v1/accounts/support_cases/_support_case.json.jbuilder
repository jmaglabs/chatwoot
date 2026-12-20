json.extract! support_case, :id, :title, :details, :resolution, :status, :outcome, :waiting_on, :attention, :created_at, :acknowledged_at, :resolved_at
json.pending_question Crm::AiAgents::PendingQuestion.for_case(support_case)
json.conversation_id support_case.conversation.display_id
json.pilot_origin support_case.pilot?
json.contact_name support_case.conversation.contact&.name
json.inbox_name support_case.conversation.inbox&.name
json.acknowledged_by_name support_case.acknowledged_by&.name
json.resolved_by_name support_case.resolved_by&.name
json.agent_name support_case.crm_ai_agent&.name
