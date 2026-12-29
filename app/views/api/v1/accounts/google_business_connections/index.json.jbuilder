# Never include the refresh token, the client id or the client secret here.
json.configured GoogleBusiness::Login.new.configured?
# Why the AI of the account cannot write now (a code), or null.
json.ai_problem GoogleBusiness::AiStatus.new(Current.account).problem
json.connections google_business_connections do |connection|
  json.id connection.id
  # The name of the Google account, or null while Google did not say it.
  json.google_account connection.google_account_title
  json.connected_at connection.connected_at&.iso8601
  json.connected_by connection.connected_by&.name
  json.token_status connection.token_status
  json.token_error connection.token_error
  # The login changed and Google did not say yet which of the profiles it reaches.
  json.profiles_to_check connection.profiles_to_check?
  profiles = connection.profiles.sort_by { |profile| [profile.title.downcase, profile.id] }
  json.profiles profiles do |profile|
    json.id profile.id
    json.location_name profile.location_name
    json.title profile.title
    json.address profile.address
    json.lost profile.lost_at.present?
    json.reviews_error profile.reviews_error
    json.ai_mode profile.ai_mode
    json.ai_instructions profile.ai_instructions
  end
end
