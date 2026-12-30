json.payload do
  json.array! @notices do |notice|
    conversation = notice.conversation
    json.id notice.id
    json.kind notice.kind
    json.created_at notice.created_at.to_i
    json.note notice.note_message&.content
    json.actor do
      json.name notice.actor&.name
      json.avatar_url notice.actor&.avatar_url
    end
    json.conversation do
      json.id conversation.display_id
      json.contact_name conversation.contact&.name
      json.inbox_name conversation.inbox&.name
      json.assignee_name conversation.assignee&.name
      json.team_name conversation.team&.name
      json.can_open @open_ids.include?(conversation.id)
    end
  end
end
