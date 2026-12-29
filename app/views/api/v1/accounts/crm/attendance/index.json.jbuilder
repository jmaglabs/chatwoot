json.meta do
  json.tab @tab
  json.type @type
  json.page @page
  json.per_page Api::V1::Accounts::Crm::AttendanceController::PER_PAGE
  json.counts @counts
  json.query @query
  json.late @late
  json.type_counts @type_counts if @type_counts
  json.team @team_summary if @team_summary
end
json.payload @conversations do |conversation|
  json.partial! 'conversation', conversation: conversation
  json.partial! 'who', who: @who[conversation.id]
  # Nobody assigned, but a person took it through an AI alert: who and when.
  taker = @takers[conversation.id]
  json.taken_by_id taker&.dig(:user)&.id
  json.taken_by_name taker&.dig(:user)&.name
  json.taken_by_avatar_url taker&.dig(:user)&.avatar_url
  json.taken_at taker&.dig(:at)&.iso8601
  json.preview @previews[conversation.id]
  json.ai_paused_reason @paused_reasons[conversation.id]
  json.ai_analysis @analyses[conversation.id]
  owner = @owners[conversation.contact_id]
  json.contact_owner_id owner&.id
  json.contact_owner_name owner&.name
  json.contact_owned_by_me owner.present? && owner.id == Current.user&.id
  json.partial! 'handoff', handoff: @alerts[:handoffs][conversation.id], conversation: conversation,
                           needs_guidance: @needs_guidance_ids.include?(conversation.id)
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
