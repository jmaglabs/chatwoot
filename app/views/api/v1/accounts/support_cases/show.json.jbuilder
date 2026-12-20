json.partial! 'api/v1/accounts/support_cases/support_case', support_case: @support_case

events = @support_case.events.includes(:user).to_a
block = Crm::SupportCases.delivery_block(@support_case.conversation) unless @support_case.resolved_at?
json.delivery_block do
  json.code block
  json.message Crm::SupportCases.reason_text(block)
end
json.can_retry Crm::SupportCases::Retry.retryable(@support_case).present?
json.events do
  json.array! events do |event|
    json.extract! event, :id, :kind, :content, :customer_text, :delivery_status, :created_at, :delivered_at, :scheduled_at
    json.delivery_message Crm::SupportCases.reason_text(event.delivery_reason)
    json.user_name event.user&.name
  end
end
# Only after an answer kept as guidance. knowledge: 'suggested', 'queue_full' or nil.
if @guidance
  json.guidance do
    json.note_id @guidance.note.id
    json.knowledge @guidance.knowledge
  end
end
