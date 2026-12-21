json.array! @custom_roles do |custom_role|
  json.partial! 'api/v1/models/custom_role', formats: [:json], resource: custom_role
  json.people_count @people_count.fetch(custom_role.id, 0)
end
