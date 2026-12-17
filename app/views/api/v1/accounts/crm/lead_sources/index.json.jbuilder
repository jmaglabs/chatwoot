json.payload @lead_sources do |lead_source|
  rules = @lead_rules.select { |rule| rule.any_lead_source || rule.lead_source_id == lead_source.id }
  json.partial! 'api/v1/accounts/crm/lead_sources/lead_source', lead_source: lead_source, rules: rules
end
