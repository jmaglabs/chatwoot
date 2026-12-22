json.id menu.id
json.name menu.name
json.greeting menu.greeting
json.timeout_seconds menu.timeout_seconds
json.max_attempts menu.max_attempts
json.options menu.options
json.fallback menu.fallback
json.inboxes inboxes[menu.id]
json.updated_at menu.updated_at.to_i
json.greeting_audio menu.greeting_audio_payload&.merge(url: rails_blob_path(menu.greeting_audio, only_path: true))
