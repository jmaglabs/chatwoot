json.id campaign.id
json.name campaign.name
json.kind campaign.kind
json.status campaign.status
json.content campaign.content
json.followup_flow do
  if campaign.followup_flow
    json.id campaign.followup_flow.id
    json.name campaign.followup_flow.name
    json.active campaign.followup_flow.active
  else
    json.nil!
  end
end
json.audience campaign.audience || {}
json.recipients_count campaign.recipients_count
json.counts progress.counts(campaign)
json.editable campaign.editable?
json.cancellable campaign.cancellable?
json.deletable campaign.deletable?
%i[created_by started_by].each do |field|
  user = campaign.public_send(field)
  json.set! field do
    if user
      json.id user.id
      json.name user.name
    else
      json.nil!
    end
  end
end
json.started_at campaign.started_at&.iso8601
json.finished_at campaign.finished_at&.iso8601
json.created_at campaign.created_at&.iso8601
json.updated_at campaign.updated_at&.iso8601
