json.meta do
  json.tab @tab
  json.type @type
  json.page @page
  json.per_page Api::V1::Accounts::Crm::AttendanceController::PER_PAGE
  json.counts @counts
end
json.payload @conversations do |conversation|
  json.partial! 'conversation', conversation: conversation
  json.preview @previews[conversation.id]
  json.ai_paused_reason @paused_reasons[conversation.id]
  owner = @owners[conversation.contact_id]
  json.contact_owner_id owner&.id
  json.contact_owner_name owner&.name
  json.contact_owned_by_me owner.present? && owner.id == Current.user&.id
  handoff = @alerts[:handoffs][conversation.id]
  if handoff
    json.handoff do
      json.extract! handoff, :id, :reason, :status, :summary
      json.pending_question Crm::AiAgents::PendingQuestion.for_handoff(handoff)
      json.needs_guidance @needs_guidance_ids.include?(conversation.id)
      json.agent_name handoff.crm_ai_agent&.name
      json.acknowledged_by_name handoff.acknowledged_by&.name
      json.acknowledged_at handoff.acknowledged_at&.iso8601
      json.created_at handoff.created_at&.iso8601
    end
  else
    json.handoff nil
  end
  json.cases(@alerts[:cases].fetch(conversation.id, [])) do |support_case|
    json.extract! support_case, :id, :title, :details, :status, :waiting_on, :attention
    json.pending_question Crm::AiAgents::PendingQuestion.for_case(support_case)
    json.pilot_origin support_case.pilot?
    json.agent_name support_case.crm_ai_agent&.name
    json.acknowledged_by_name support_case.acknowledged_by&.name
    json.acknowledged_at support_case.acknowledged_at&.iso8601
    json.created_at support_case.created_at&.iso8601
  end
end
