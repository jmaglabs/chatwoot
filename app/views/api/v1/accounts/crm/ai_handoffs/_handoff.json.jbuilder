conversation = handoff.conversation
json.id handoff.id
json.reason handoff.reason
json.status handoff.status
json.summary handoff.summary
json.pending_question Crm::AiAgents::PendingQuestion.for_handoff(handoff)
# true: goes back to the AI only with guidance (Crm::AiAgents::GiveBack).
json.needs_guidance needs_guidance
json.can_give_back !Crm::AiAgents::GiveBack.taken?(conversation)
json.crm_ai_agent_id handoff.crm_ai_agent_id
json.agent_name handoff.crm_ai_agent&.name
json.conversation_id conversation.display_id
json.inbox_id conversation.inbox_id
json.inbox_name conversation.inbox&.name
json.contact_name conversation.contact&.name
json.assignee_name conversation.assignee&.name
json.conversation_status conversation.status
json.acknowledged_by_name handoff.acknowledged_by&.name
json.released_by_name handoff.released_by&.name
json.acknowledged_at handoff.acknowledged_at&.iso8601
json.released_at handoff.released_at&.iso8601
json.created_at handoff.created_at&.iso8601
