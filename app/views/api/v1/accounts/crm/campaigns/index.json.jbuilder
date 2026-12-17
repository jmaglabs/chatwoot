json.payload @campaigns do |campaign|
  json.partial! 'api/v1/accounts/crm/campaigns/campaign', campaign: campaign, progress: @progress
  json.funnel_name @funnel_names[campaign.audience['funnel_id']]
end
