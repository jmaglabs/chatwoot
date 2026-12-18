# Never include the refresh token, the client id or the client secret here.
json.configured Crm::AdSpend::GoogleLogin.new.configured?
json.callback_url Crm::AdSpend::GoogleLogin.callback_url
json.connected @connection.token_configured?
json.connected_at @connection.connected_at&.iso8601
json.connected_by @connection.connected_by&.name
json.token_status @connection.token_status
json.token_error @connection.token_error
json.ads do
  json.partial! 'api/v1/accounts/crm/ad_accounts/chosen', connection: @connection
end
