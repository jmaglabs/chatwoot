json.id chatbot.id
json.name chatbot.name
json.description chatbot.description
json.enabled chatbot.enabled
json.has_draft !chatbot.draft.nil?
json.draft_saved_at chatbot.draft_saved_at&.iso8601
json.updated_at chatbot.updated_at.iso8601
json.published do
  version = chatbot.published_version
  if version
    json.partial! 'api/v1/accounts/crm/chatbot_versions/version', version: version, chatbot: chatbot
  else
    json.nil!
  end
end
json.inboxes chatbot.inboxes.sort_by(&:name) do |inbox|
  json.id inbox.id
  json.name inbox.name
  json.channel_type inbox.channel_type
end
