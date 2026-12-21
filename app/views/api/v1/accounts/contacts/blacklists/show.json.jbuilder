json.contact_id @contact.id
json.blacklisted @entry.present?
json.reason @entry&.reason
json.created_at @entry&.created_at&.iso8601
if @entry&.created_by
  json.created_by do
    json.id @entry.created_by.id
    json.name @entry.created_by.available_name
  end
else
  json.created_by nil
end
# Another contact in the blacklist with the same phone, email or channel.
if @entry&.contact && @entry.contact_id != @contact.id
  json.same_person_as do
    json.id @entry.contact.id
    json.name @entry.contact.name
  end
else
  json.same_person_as nil
end
json.can_remove @can_remove
