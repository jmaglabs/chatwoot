json.id conversation.display_id
json.status conversation.status
json.contact_name conversation.contact&.name
json.inbox_id conversation.inbox_id
json.inbox_name conversation.inbox&.name
json.assignee_id conversation.assignee_id
json.assignee_name conversation.assignee&.name
json.assignee_avatar_url conversation.assignee&.avatar_url
json.co_assignees(conversation.co_assignees.map { |user| { id: user.id, name: user.name, avatar_url: user.avatar_url } })
json.invited_people(conversation.invited_people.map { |user| { id: user.id, name: user.name, avatar_url: user.avatar_url } })
json.team_id conversation.team_id
json.team_name conversation.team&.name
json.waiting_since conversation.waiting_since&.iso8601
json.last_activity_at conversation.last_activity_at&.iso8601
# The list reads the blocks of its page at once (@ai_blocked_contact_ids); one conversation asks alone.
json.contact_ai_blocked(
  @ai_blocked_contact_ids ? @ai_blocked_contact_ids.include?(conversation.contact_id) : CrmContactAiBlock.blocked?(conversation.contact_id)
)
