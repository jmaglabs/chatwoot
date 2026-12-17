json.id export.id
json.status export.display_status
json.include_private export.include_private?
json.since export.options['since']
json.until export.options['until']
json.time_zone export.options['time_zone']
json.messages_count export.messages_count
json.content_sha256 export.content_sha256
json.file_sha256 export.file_sha256
json.file_size export.file_size
json.error_message export.error_message
json.downloadable export.downloadable?
json.created_at export.created_at.to_i
json.completed_at export.completed_at&.to_i
json.expires_at export.expires_at&.to_i
if export.user
  json.user do
    json.id export.user.id
    json.name export.user.available_name
  end
else
  json.user nil
end
