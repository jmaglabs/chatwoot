json.id event.id
json.status event.status
json.error_code event.error_code
# Form names of the missing or invalid fields of a refused lead.
json.error_fields event.error_fields
json.created_at event.created_at&.iso8601
json.payload_excerpt event.payload_excerpt
json.contact event.contact ? { id: event.contact.id, name: event.contact.name } : nil
json.task event.task ? { id: event.task.id, title: event.task.title, funnel_id: event.task.funnel_id } : nil
