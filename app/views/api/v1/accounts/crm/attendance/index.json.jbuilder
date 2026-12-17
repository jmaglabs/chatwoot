json.meta do
  json.tab @tab
  json.page @page
  json.per_page Api::V1::Accounts::Crm::AttendanceController::PER_PAGE
  json.counts @counts
end
json.payload @conversations do |conversation|
  json.partial! 'conversation', conversation: conversation
  json.preview @previews[conversation.id]
  json.ai_paused_reason @paused_reasons[conversation.id]
end
