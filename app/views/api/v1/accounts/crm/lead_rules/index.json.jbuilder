json.payload @lead_rules do |lead_rule|
  json.partial! 'api/v1/accounts/crm/lead_rules/lead_rule', lead_rule: lead_rule
end
