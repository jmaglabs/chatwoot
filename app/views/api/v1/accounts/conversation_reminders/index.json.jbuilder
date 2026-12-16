json.payload do
  json.array! @reminders, partial: 'api/v1/accounts/conversation_reminders/reminder', as: :reminder
end
json.next_page @reminders.next_page
