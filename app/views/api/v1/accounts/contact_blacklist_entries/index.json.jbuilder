json.meta do
  json.count @entries.total_count
  json.current_page @entries.current_page
  json.per_page @entries.limit_value
  json.can_remove @can_remove
end
json.payload do
  json.array! @entries do |entry|
    json.id entry.id
    json.reason entry.reason
    json.created_at entry.created_at.iso8601
    json.created_by_name entry.created_by&.available_name
    # nil when the contact was deleted: the person stays blocked.
    if entry.contact
      json.contact do
        json.extract! entry.contact, :id, :name, :email, :phone_number
        json.thumbnail entry.contact.avatar_url
      end
    else
      json.contact nil
    end
  end
end
