# Never include the token itself: only whether one is saved.
connection = @connection
datasets = CrmMetaDataset.where(account_id: connection.account_id).index_by(&:inbox_id)
whatsapp_inboxes = Current.account.inboxes.where(channel_type: 'Channel::Whatsapp').includes(:channel).order(:name)

json.module_enabled MetaCapi::Gate.module_on?(Current.account)
json.enabled connection.enabled
json.ready connection.ready?
json.graph_version MetaCapi::Client::GRAPH_VERSION
json.token_configured connection.token_configured?
json.token_status connection.token_status
json.token_error connection.token_error
json.token_checked_at connection.token_checked_at&.iso8601
json.required_permissions MetaCapi::TokenCheck::REQUIRED_PERMISSIONS
json.test_event_code connection.test_event_code
json.test_mode connection.test_mode
json.ldu_enabled connection.ldu_enabled
json.currency connection.currency
json.terms_version CrmMetaConnection::TERMS_VERSION
json.terms_accepted connection.terms_accepted?
json.terms_accepted_at connection.terms_accepted_at&.iso8601
if connection.terms_accepted_by
  json.terms_accepted_by do
    json.id connection.terms_accepted_by.id
    json.name connection.terms_accepted_by.name
  end
else
  json.terms_accepted_by nil
end
json.last_test do
  json.at connection.last_test_at&.iso8601
  json.status connection.last_test_status
  json.message connection.last_test_message
end
if @test_outcome
  json.test_result do
    json.ok @test_outcome.ok
    json.message @test_outcome.message
    json.fbtrace_id @test_outcome.fbtrace_id
  end
end
json.events MetaCapi::Events::NAMES
summary = CrmConversionEvent.summary_for(connection.account_id)
json.summary do
  json.last_sent_at summary[:last_sent_at]&.iso8601
  json.sent_24h summary[:sent_24h]
  json.failed_24h summary[:failed_24h]
  json.waiting summary[:waiting]
end
if connection.alert_kind.present?
  json.alert do
    json.kind connection.alert_kind
    json.message connection.alert_message
    json.at connection.alerted_at&.iso8601
  end
else
  json.alert nil
end
json.inboxes whatsapp_inboxes do |inbox|
  dataset = datasets[inbox.id]
  json.id inbox.id
  json.name inbox.name
  json.provider inbox.channel.provider
  json.waba_id CrmMetaDataset.waba_id_for(inbox)
  json.unsupported_reason CrmMetaDataset.unsupported_reason(inbox)
  json.dataset_id dataset&.dataset_id
  json.page_id dataset&.page_id
  json.enabled dataset ? dataset.enabled : true
  json.linked_at dataset&.linked_at&.iso8601
end
# Ad accounts whose spend the CRM reads; nil with the Ads module off.
if AccountModules.enabled?(Current.account, 'crm_ads')
  json.ads do
    json.permission connection.ads_permission
    json.required_permission MetaCapi::TokenCheck::ADS_PERMISSION
    json.accounts CrmAdAccount.meta.enabled.where(account_id: connection.account_id).order(:name, :id) do |ad_account|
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
  end
else
  json.ads nil
end
json.updated_at connection.updated_at&.iso8601
