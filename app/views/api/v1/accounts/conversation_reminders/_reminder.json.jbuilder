json.id reminder.id
json.conversation_id reminder.conversation.display_id
json.account_id reminder.account_id
json.remind_at reminder.remind_at.iso8601
json.note reminder.note
json.status reminder.status
json.cancel_on_reply reminder.cancel_on_reply
json.cancelled_reason reminder.cancelled_reason
json.notified_at reminder.notified_at&.iso8601
json.completed_at reminder.completed_at&.iso8601
json.created_at reminder.created_at.iso8601
json.user do
  json.id reminder.user.id
  json.name reminder.user.name
  json.thumbnail reminder.user.avatar_url
end
if reminder.created_by.present?
  json.created_by do
    json.id reminder.created_by.id
    json.name reminder.created_by.name
  end
else
  json.created_by nil
end
json.conversation do
  json.display_id reminder.conversation.display_id
  json.contact_name reminder.conversation.contact&.name
  json.inbox_id reminder.conversation.inbox_id
  json.inbox_name reminder.conversation.inbox&.name
end
json.can_manage reminder.manageable_by?(current_user, Current.account_user)
