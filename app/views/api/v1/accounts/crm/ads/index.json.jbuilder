json.payload @ads do |ad|
  json.partial! 'api/v1/accounts/crm/ads/ad', ad: ad, metrics: @metrics.fetch(ad.id)
end
json.totals @totals
json.next_page @ads.next_page
