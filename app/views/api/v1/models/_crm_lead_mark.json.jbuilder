json.origin lead_mark.origin
json.origin_name lead_mark.origin_label
json.marked_at lead_mark.marked_at.iso8601
json.status lead_mark.status
json.status_changed_at lead_mark.status_changed_at&.iso8601
json.temperature lead_mark.temperature
json.temperature_auto lead_mark.temperature_auto
json.temperature_changed_at lead_mark.temperature_changed_at&.iso8601
json.last_contact_message_at lead_mark.last_contact_message_at&.iso8601
json.lost_reason lead_mark.lost_reason if lead_mark.lost?
json.lost_reason_text lead_mark.lost_reason_text if lead_mark.lost?
json.interest lead_mark.interest
json.estimated_value_cents lead_mark.estimated_value_cents
json.next_step lead_mark.next_step
json.next_step_at lead_mark.next_step_at&.iso8601
json.next_step_overdue lead_mark.next_step_overdue?
json.expected_close_on lead_mark.expected_close_on&.iso8601
