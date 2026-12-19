json.payload do
  json.partial! 'api/v1/accounts/crm/chatbots/chatbot', chatbot: @chatbot
  json.active_conversations @chatbot.runs.active.count
  json.flow @chatbot.current_flow
  # What is missing before it can be published.
  json.problems Crm::Chatbots::Validator.new(@chatbot.current_flow, account: Current.account, chatbot: @chatbot).errors
end
