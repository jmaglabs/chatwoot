sender_data_by_sender = @messages.filter_map(&:sender).uniq.index_with(&:push_event_data)

json.thread do
  json.partial! 'api/v1/accounts/webmail/threads/thread', row: @row
  json.inbox_email @thread.inbox.channel.try(:email)
  json.can_delete @can_delete
end

json.messages @messages do |message|
  json.partial! 'api/v1/models/message', message: message, sender_data: sender_data_by_sender[message.sender]
end
