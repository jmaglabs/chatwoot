json.origin lead_mark.origin
json.origin_name lead_mark.origin_label
json.marked_at lead_mark.marked_at.iso8601
json.status lead_mark.status
json.status_changed_at lead_mark.status_changed_at&.iso8601
json.temperature lead_mark.temperature
json.lost_reason lead_mark.lost_reason if lead_mark.lost?
json.lost_reason_text lead_mark.lost_reason_text if lead_mark.lost?
