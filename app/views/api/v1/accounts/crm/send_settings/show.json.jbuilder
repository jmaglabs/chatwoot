json.opt_out_keywords @settings.opt_out_keywords
json.default_keywords CrmSendSetting::DEFAULT_KEYWORDS
json.opt_out_enabled @settings.opt_out_enabled
json.paused @settings.paused
json.paused_at @settings.paused_at&.iso8601
json.pause_reason @settings.pause_reason
if @settings.paused_by
  json.paused_by do
    json.id @settings.paused_by.id
    json.name @settings.paused_by.name
  end
else
  json.paused_by nil
end
json.queued_count CrmOutboundMessage.queued.where(account_id: @settings.account_id).count
json.opted_out_count CrmContactOptOut.where(account_id: @settings.account_id).count
json.updated_at @settings.updated_at&.iso8601
