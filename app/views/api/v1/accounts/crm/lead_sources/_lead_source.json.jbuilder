json.id lead_source.id
json.name lead_source.name
json.active lead_source.active
json.labels lead_source.labels
json.field_mapping lead_source.field_mapping
json.form_fields lead_source.fields_list
json.require_contact_identity lead_source.require_contact_identity
json.public_url lead_source.public_url
json.received_count lead_source.received_count
json.last_received_at lead_source.last_received_at&.iso8601
json.created_at lead_source.created_at&.iso8601
json.updated_at lead_source.updated_at&.iso8601
# Funnel, stage, inbox and assignee now live in the lead rules. A source
# converted by the migration points to the rule that got its old settings.
json.converted_rule_id lead_source.converted_rule_id
rules = local_assigns.fetch(:rules) { lead_source.linked_rules.to_a }
json.rules rules do |rule|
  json.id rule.id
  json.name rule.name
  json.active rule.active
  json.any_lead_source rule.any_lead_source
  json.funnel_name rule.funnel&.name
end
