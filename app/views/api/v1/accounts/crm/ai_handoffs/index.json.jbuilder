# customer_waiting is only for the alerts of one conversation, all of the same one.
one_conversation = params[:conversation_id].present? && @handoffs.any?
customer_waiting = one_conversation && Crm::AiAgents::GiveBack.customer_waiting?(@handoffs.first.conversation)
json.payload @handoffs do |handoff|
  json.partial! 'api/v1/accounts/crm/ai_handoffs/handoff',
                handoff: handoff, needs_guidance: @needs_guidance_ids.include?(handoff.conversation_id)
  json.customer_waiting customer_waiting if one_conversation
end
