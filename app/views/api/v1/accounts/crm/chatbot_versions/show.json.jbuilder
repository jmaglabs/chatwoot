json.payload do
  json.partial! 'api/v1/accounts/crm/chatbot_versions/version', version: @version, chatbot: @chatbot
  json.flow @version.flow
end
