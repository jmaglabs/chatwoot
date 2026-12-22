json.payload do
  json.array! @conversations do |conversation|
    json.id conversation.display_id
    json.contact_name conversation.contact&.name
    json.assignee_id conversation.assignee_id
    json.assignee_name conversation.assignee&.name
    json.assignee_avatar_url conversation.assignee&.avatar_url
    json.inbox_id conversation.inbox_id
    json.inbox_name conversation.inbox&.name
    json.team_id conversation.team_id
    json.team_name conversation.team&.name
    json.waiting_since conversation.waiting_since
    json.partial! 'api/v1/accounts/crm/attendance/who', who: @who[conversation.id]
  end
end
json.next_page @conversations.next_page
