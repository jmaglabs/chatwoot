json.payload @versions do |version|
  json.partial! 'api/v1/accounts/crm/chatbot_versions/version', version: version, chatbot: @chatbot
end
