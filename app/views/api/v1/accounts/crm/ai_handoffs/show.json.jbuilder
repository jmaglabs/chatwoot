json.payload do
  json.partial! 'api/v1/accounts/crm/ai_handoffs/handoff', handoff: @handoff
end
