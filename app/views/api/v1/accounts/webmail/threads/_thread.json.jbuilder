conversation = row.conversation
contact = conversation.contact

json.id conversation.display_id
json.inbox_id conversation.inbox_id
json.inbox_name conversation.inbox&.name
json.subject conversation.additional_attributes&.dig('mail_subject')
json.status conversation.status
json.snippet row.snippet
json.unread row.unread
json.messages_count row.messages_count
json.has_attachments row.has_attachments
json.starred row.starred
json.mailbox_folder row.mailbox_folder
json.labels conversation.cached_label_list_array
json.last_activity_at conversation.last_activity_at.to_i
json.last_outgoing_at row.last_outgoing_at&.to_i
# Date of the newest email (its Date header), for the list and its order.
json.last_message_at (row.last_message_at || conversation.last_activity_at).to_i

json.contact do
  json.id contact&.id
  json.name contact&.name
  json.email contact&.email
  json.thumbnail contact&.avatar_url
end
