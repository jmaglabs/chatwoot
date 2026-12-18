json.payload do
  json.partial! 'api/v1/accounts/crm/ai_handoffs/handoff', handoff: @handoff
  # false: nothing answers on its own in the inbox any more.
  json.ai_active @handoff.conversation.inbox.active_bot?
end
