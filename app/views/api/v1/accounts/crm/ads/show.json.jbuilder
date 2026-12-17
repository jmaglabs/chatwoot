json.partial! 'api/v1/accounts/crm/ads/ad', ad: @ad, metrics: @metrics
json.daily @daily
json.clicks @clicks do |click|
  json.id click.id
  json.clicked_at click.clicked_at
  json.contact_id click.contact_id
  json.contact_name click.contact&.name
  json.conversation_id click.conversation&.display_id
  json.lead @lead_contact_ids.include?(click.contact_id)
end
