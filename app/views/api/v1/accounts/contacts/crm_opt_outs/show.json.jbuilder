json.contact_id @contact.id
json.opted_out @opt_out.present?
json.reason @opt_out&.reason
json.keyword @opt_out&.keyword
json.source_message_id @opt_out&.source_message_id
json.created_at @opt_out&.created_at&.iso8601
if @opt_out&.created_by
  json.created_by do
    json.id @opt_out.created_by.id
    json.name @opt_out.created_by.name
  end
else
  json.created_by nil
end
json.can_remove @can_remove
json.marketing_opted_out_at @marketing_opt_out&.changed_at&.iso8601
