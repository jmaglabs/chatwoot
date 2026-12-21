json.payload do
  json.partial! 'api/v1/accounts/crm/ai_handoffs/handoff',
                handoff: @handoff, needs_guidance: Crm::AiAgents::GiveBack.needs_guidance?(@handoff.conversation)
  json.customer_waiting Crm::AiAgents::GiveBack.customer_waiting?(@handoff.conversation)
  # false: nothing answers on its own in the inbox any more.
  json.ai_active @handoff.conversation.inbox.active_bot?
  # Only after a give back with guidance. knowledge: 'suggested', 'queue_full' or nil.
  if @guidance
    json.guidance do
      json.note_id @guidance.note.id
      json.knowledge @guidance.knowledge
    end
  end
end
