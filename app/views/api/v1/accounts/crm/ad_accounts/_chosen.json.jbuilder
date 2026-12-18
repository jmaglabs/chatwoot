# Ad accounts whose spend the report reads, and how the reading goes.
chosen = CrmAdAccount.on_platform(connection.ads_platform).enabled.where(account_id: connection.account_id).order(:name, :id)
json.accounts chosen do |ad_account|
  json.external_id ad_account.external_id
  json.name ad_account.name
  json.currency ad_account.currency
  json.time_zone ad_account.time_zone
  json.status ad_account.sync_status
  json.error ad_account.sync_error
  json.last_synced_at ad_account.last_synced_at&.iso8601
  json.retry_at ad_account.retry_at&.iso8601
  json.history_loaded ad_account.history_loaded?
end
