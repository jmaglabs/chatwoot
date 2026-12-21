json.contact_id @contact.id
json.ai_blocked @block.present?
json.created_at @block&.created_at&.iso8601
if @block&.created_by
  json.created_by do
    json.id @block.created_by.id
    json.name @block.created_by.available_name
  end
else
  json.created_by nil
end
