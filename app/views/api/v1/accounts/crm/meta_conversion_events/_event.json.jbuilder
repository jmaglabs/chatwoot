# No phone, e-mail or click id: only the contact name, to find the person.
json.id event.id
json.meta_event event.meta_event
json.event_time event.event_time&.iso8601
json.created_at event.created_at&.iso8601
json.sent_at event.sent_at&.iso8601
json.status event.status
json.skip_reason event.skip_reason
json.retryable event.retryable
json.can_retry event.manual_retry_allowed?
json.attempts event.attempts
json.http_status event.http_status
json.error_code event.error_code
json.error_subcode event.error_subcode
json.error_message event.error_message
json.fbtrace_id event.fbtrace_id
json.test event.test
json.value event.value&.to_f
json.currency event.currency
json.conversation_id event.conversation_id
if event.contact
  json.contact do
    json.id event.contact.id
    json.name event.contact.name
  end
else
  json.contact nil
end
if event.ad
  json.ad do
    json.id event.ad.id
    json.headline event.ad.headline
  end
else
  json.ad nil
end
