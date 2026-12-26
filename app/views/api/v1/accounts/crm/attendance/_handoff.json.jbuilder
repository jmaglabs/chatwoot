# The AI handoff that keeps the conversation's AI paused, when there is one.
if handoff
  json.handoff do
    json.extract! handoff, :id, :reason, :status, :summary
    json.pending_question Crm::AiAgents::PendingQuestion.for_handoff(handoff)
    json.needs_guidance needs_guidance
    json.can_give_back !Crm::AiAgents::GiveBack.taken?(conversation)
    json.agent_name handoff.crm_ai_agent&.name
    json.acknowledged_by_name handoff.acknowledged_by&.name
    json.acknowledged_at handoff.acknowledged_at&.iso8601
    json.created_at handoff.created_at&.iso8601
  end
else
  json.handoff nil
end
