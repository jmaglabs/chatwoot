count = @audience.count
json.count count
json.max_recipients Crm::Campaigns::Audience::MAX_RECIPIENTS
json.over_limit count > Crm::Campaigns::Audience::MAX_RECIPIENTS
json.opted_out_count @audience.opted_out_count
json.account_paused CrmSendSetting.paused?(Current.account)
json.sample @audience.sample do |task|
  conversation = task.conversation
  json.id task.id
  json.title task.title
  json.stage_name task.stage&.name
  json.contact_name conversation&.contact&.name
  json.inbox_name conversation&.inbox&.name
  json.conversation_display_id conversation&.display_id
end
