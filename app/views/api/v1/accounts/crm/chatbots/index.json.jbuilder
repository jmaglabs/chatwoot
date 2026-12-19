json.payload @chatbots do |chatbot|
  json.partial! 'api/v1/accounts/crm/chatbots/chatbot', chatbot: chatbot
  json.active_conversations @active_runs.fetch(chatbot.id, 0)
end
