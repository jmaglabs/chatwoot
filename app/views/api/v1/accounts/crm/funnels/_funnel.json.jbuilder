json.id funnel.id
json.name funnel.name
json.description funnel.description
json.template funnel.template
json.event_routes funnel.event_routes || {}
CrmFunnel::AUTOMATION_FLAGS.each { |flag| json.set! flag, funnel.public_send(flag) }
json.member_ids funnel.funnel_members.map(&:user_id)
json.inbox_ids funnel.funnel_inboxes.map(&:inbox_id)
json.stages funnel.stages do |stage|
  json.partial! 'api/v1/accounts/crm/stages/stage', stage: stage
end
json.created_at funnel.created_at&.iso8601
json.updated_at funnel.updated_at&.iso8601
