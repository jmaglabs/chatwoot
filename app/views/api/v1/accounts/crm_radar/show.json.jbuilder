json.payload do
  json.array! @conversations do |conversation|
    json.id conversation.display_id
    json.contact_name conversation.contact&.name
    json.assignee_id conversation.assignee_id
    json.assignee_name conversation.assignee&.name
    json.inbox_id conversation.inbox_id
    json.waiting_since conversation.waiting_since
  end
end
json.next_page @conversations.next_page
