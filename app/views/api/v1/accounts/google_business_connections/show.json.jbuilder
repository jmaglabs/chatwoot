# Never include the refresh token, the client id or the client secret here.
json.configured GoogleBusiness::Login.new.configured?
json.connected @connection.token_configured?
json.connected_at @connection.connected_at&.iso8601
json.connected_by @connection.connected_by&.name
json.token_status @connection.token_status
json.token_error @connection.token_error
# The login changed and Google did not say yet which of the profiles it reaches.
json.profiles_to_check @connection.profiles_to_check?
# Why the AI of the account cannot write now (a code), or null.
json.ai_problem GoogleBusiness::AiStatus.new(@connection.account).problem
json.profiles @connection.profiles.order(:title) do |profile|
  json.id profile.id
  json.location_name profile.location_name
  json.title profile.title
  json.address profile.address
  json.lost profile.lost_at.present?
  json.reviews_error profile.reviews_error
  json.ai_mode profile.ai_mode
  json.ai_instructions profile.ai_instructions
end
