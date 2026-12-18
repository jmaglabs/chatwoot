# The search fields show the email next to the name, and it is also what the search term is matched against.
json.resources resources do |user|
  json.id user.id
  json.dashboard_display_name @dashboard.display_resource(user)
  json.email user.email
end
