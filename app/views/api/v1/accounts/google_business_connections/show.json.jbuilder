# Never include the refresh token, the client id or the client secret here.
json.configured GoogleBusiness::Login.new.configured?
json.connected @connection.token_configured?
json.connected_at @connection.connected_at&.iso8601
json.connected_by @connection.connected_by&.name
json.token_status @connection.token_status
json.token_error @connection.token_error
json.profiles @connection.profiles.order(:title) do |profile|
  json.location_name profile.location_name
  json.title profile.title
  json.address profile.address
end
