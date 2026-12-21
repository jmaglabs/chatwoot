json.partial! 'api/v1/models/custom_role', formats: [:json], resource: @custom_role
json.people_count @custom_role.account_users.count
