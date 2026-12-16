json.payload @handoffs do |handoff|
  json.partial! 'api/v1/accounts/crm/ai_handoffs/handoff', handoff: handoff
end
