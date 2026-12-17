json.partial! 'api/v1/accounts/crm/campaigns/campaign', campaign: @campaign, progress: @progress

audience = @campaign.audience || {}
funnel = CrmFunnel.find_by(account_id: @campaign.account_id, id: audience['funnel_id'])
json.audience_names do
  json.funnel funnel ? { id: funnel.id, name: funnel.name } : nil
  json.stages(funnel ? funnel.stages.where(id: audience['stage_ids'] || []).order(:position).map { |stage| { id: stage.id, name: stage.name } } : [])
  json.inboxes(Inbox.where(account_id: @campaign.account_id, id: audience['inbox_ids'] || []).order(:name).map do |inbox|
    { id: inbox.id, name: inbox.name }
  end)
  json.label audience['label']
end

json.recipients @recipients do |recipient|
  status, error_code = @progress.state(recipient)
  conversation = recipient.conversation
  contact = conversation&.contact
  json.id recipient.id
  json.status status
  json.error_code error_code
  json.card recipient.crm_task ? { id: recipient.crm_task.id, title: recipient.crm_task.title } : nil
  json.contact contact ? { id: contact.id, name: contact.name } : nil
  json.conversation conversation ? { id: conversation.id, display_id: conversation.display_id } : nil
  json.inbox conversation&.inbox ? { id: conversation.inbox.id, name: conversation.inbox.name } : nil
  json.followup_run recipient.followup_run ? { id: recipient.followup_run.id, status: recipient.followup_run.status } : nil
  json.updated_at recipient.updated_at&.iso8601
end
