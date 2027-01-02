json.id resource.id
json.avatar_url resource.try(:avatar_url)
json.channel_id resource.channel_id
json.name resource.name
json.channel_type resource.channel_type
json.greeting_enabled resource.greeting_enabled
json.greeting_message resource.greeting_message
json.working_hours_enabled resource.working_hours_enabled
json.enable_email_collect resource.enable_email_collect
json.csat_survey_enabled resource.csat_survey_enabled
json.csat_config resource.csat_config
json.enable_auto_assignment resource.enable_auto_assignment
json.auto_assignment_config resource.auto_assignment_config
json.out_of_office_message resource.out_of_office_message
json.working_hours resource.weekly_schedule
json.timezone resource.timezone
json.callback_webhook_url resource.callback_webhook_url
json.allow_messages_after_resolved resource.allow_messages_after_resolved
json.lock_to_single_conversation resource.lock_to_single_conversation
json.sender_name_type resource.sender_name_type
json.business_name resource.business_name
json.auto_reply_settings resource.auto_reply_settings
json.auto_reply_time_zone resource.auto_reply_time_zone.tzinfo.name
json.supports_message_reactions MessageReactions::Eligibility.inbox?(resource)
json.message_reaction_limits MessageReactions::Eligibility.limits(resource)

if resource.portal.present?
  json.help_center do
    json.name resource.portal.name
    json.slug resource.portal.slug
  end
end

## Channel specific settings
## TODO : Clean up and move the attributes into channel sub section

json.tweets_enabled resource.channel.try(:tweets_enabled) if resource.twitter?
json.provider_name resource.channel.try(:provider_name) if resource.facebook? || resource.instagram? || resource.tiktok?
json.reads_comments resource.channel.reads_comments? if resource.instagram_direct? || resource.facebook?

## WebWidget Attributes
json.allowed_domains resource.channel.try(:allowed_domains)
json.widget_color resource.channel.try(:widget_color)
json.website_url resource.channel.try(:website_url)
json.hmac_mandatory resource.channel.try(:hmac_mandatory)
json.welcome_title resource.channel.try(:welcome_title)
json.welcome_tagline resource.channel.try(:welcome_tagline)
json.web_widget_script resource.channel.try(:web_widget_script)
json.website_token resource.channel.try(:website_token)
json.selected_feature_flags resource.channel.try(:selected_feature_flags)
json.reply_time resource.channel.try(:reply_time)
if resource.web_widget?
  json.hmac_token resource.channel.try(:hmac_token) if Current.account_user&.administrator?
  json.pre_chat_form_enabled resource.channel.try(:pre_chat_form_enabled)
  json.pre_chat_form_options resource.channel.try(:pre_chat_form_options)
  json.continuity_via_email resource.channel.try(:continuity_via_email)
end

## Facebook Attributes
if resource.facebook?
  json.page_id resource.channel.try(:page_id)
  json.reauthorization_required resource.channel.try(:reauthorization_required?)
end

## Instagram Attributes
json.reauthorization_required resource.channel.try(:reauthorization_required?) if resource.instagram?
json.instagram_id resource.channel.try(:instagram_id) if resource.instagram?

## Tiktok Attributes
if resource.tiktok?
  json.business_id resource.channel.try(:business_id)
  json.reauthorization_required resource.channel.try(:reauthorization_required?)
end

## Twitter Attributes
json.profile_id resource.channel.try(:profile_id) if resource.twitter?

## LINE Attributes
json.line_channel_id resource.channel.try(:line_channel_id) if resource.channel_type == 'Channel::Line'

## Twilio Attributes
json.messaging_service_sid resource.channel.try(:messaging_service_sid)
json.phone_number resource.channel.try(:phone_number)
if resource.sms? && Current.account_user&.administrator?
  json.provider_config resource.channel.provider_config.to_h.slice('account_id', 'application_id', 'client_id')
  json.bandwidth_oauth_enabled resource.channel.oauth?
end
json.medium resource.channel.try(:medium) if resource.twilio?
if resource.twilio?
  json.content_templates resource.channel.try(:content_templates)
  json.content_templates_last_updated resource.channel.try(:content_templates_last_updated)
  if Current.account_user&.administrator?
    json.auth_token resource.channel.try(:auth_token)
    json.account_sid resource.channel.try(:account_sid)
    json.api_key_sid resource.channel.try(:api_key_sid)
  end
end

## "Ligação (Twilio)" (JMAG Labs fork). The auth token and the API key secret never leave the server.
if resource.twilio_voice?
  json.twilio_voice_recording_enabled resource.channel.recording_enabled
  if Current.account_user&.administrator?
    json.account_sid resource.channel.account_sid
    json.api_key_sid resource.channel.api_key_sid
    json.twiml_app_sid resource.channel.twiml_app_sid
    json.ring_seconds resource.channel.ring_seconds
    json.twilio_voice_webhook_urls resource.channel.webhook_urls
    json.ai_voice_settings resource.channel.ai_voice_settings
    json.menu_settings resource.channel.menu.to_h
  end
end

if resource.email?
  ## Email Channel Attributes
  json.email resource.channel.try(:email)
  json.forwarding_enabled ENV.fetch('MAILER_INBOUND_EMAIL_DOMAIN', '').present?
  json.forward_to_email resource.channel.try(:forward_to_email) if ENV.fetch('MAILER_INBOUND_EMAIL_DOMAIN', '').present?
  if Current.account_user&.administrator? && defined?(with_branded_email_layout) && with_branded_email_layout.present? &&
     Current.account.feature_enabled?(:branded_email_templates)
    json.branded_email_layout resource.branded_email_layout
  end

  ## IMAP
  if Current.account_user&.administrator?
    json.imap_login resource.channel.try(:imap_login)
    json.imap_password resource.channel.try(:imap_password)
    json.imap_address resource.channel.try(:imap_address)
    json.imap_port resource.channel.try(:imap_port)
    json.imap_enabled resource.channel.try(:imap_enabled)
    json.imap_enable_ssl resource.channel.try(:imap_enable_ssl)
    json.imap_authentication resource.channel.try(:imap_authentication)
    # Code of the problem that keeps the email fetch from working, or nil.
    json.imap_sync_error Webmail::SyncStatus.for(resource)[:error] if resource.channel.try(:imap_enabled)

    if resource.channel.try(:microsoft?) || resource.channel.try(:google?) || resource.channel.try(:legacy_google?)
      json.reauthorization_required resource.channel.try(:provider_config).empty? || resource.channel.try(:reauthorization_required?)
    end
  end

  ## SMTP
  if Current.account_user&.administrator?
    json.smtp_login resource.channel.try(:smtp_login)
    json.smtp_password resource.channel.try(:smtp_password)
    json.smtp_address resource.channel.try(:smtp_address)
    json.smtp_port resource.channel.try(:smtp_port)
    json.smtp_enabled resource.channel.try(:smtp_enabled)
    json.smtp_domain resource.channel.try(:smtp_domain)
    json.smtp_enable_ssl_tls resource.channel.try(:smtp_enable_ssl_tls)
    json.smtp_enable_starttls_auto resource.channel.try(:smtp_enable_starttls_auto)
    json.smtp_openssl_verify_mode resource.channel.try(:smtp_openssl_verify_mode)
    json.smtp_authentication resource.channel.try(:smtp_authentication)
  end
end

## API Channel Attributes
if resource.api?
  json.hmac_token resource.channel.try(:hmac_token) if Current.account_user&.administrator?
  json.secret resource.channel.try(:secret) if Current.account_user&.administrator?
  json.webhook_url resource.channel.try(:webhook_url)
  json.inbox_identifier resource.channel.try(:identifier)
  json.additional_attributes resource.channel.try(:additional_attributes)
end

json.provider resource.channel.try(:provider)

## Telegram Attributes
json.bot_name resource.channel.try(:bot_name) if resource.telegram?

### WhatsApp Channel
if resource.whatsapp?
  message_templates = resource.channel.try(:message_templates)
  json.message_templates message_templates.is_a?(Array) ? message_templates : []
  json.message_templates_last_updated resource.channel.try(:message_templates_last_updated)
  # Flows deleted in Chatwoot: their templates (Flow button) leave the template pickers.
  if resource.channel.try(:provider) == 'whatsapp_cloud'
    json.removed_whatsapp_flow_ids WhatsappFlow.removed.where(inbox_id: resource.id).pluck(:flow_id)
  end
  # JMAG Labs fork: agents of this inbox may call customers (no secret, visible to agents).
  json.whatsapp_outbound_calls resource.channel.try(:make_voice_calls?) == true
  if Current.account_user&.administrator?
    provider_config = resource.channel.try(:provider_config)
    # WAHA webhook token and HMAC key never leave the server.
    provider_config = provider_config.to_h.except('webhook_token', 'hmac_key') if resource.channel.try(:waha?)
    # Neither do the instance token and webhook secrets of Evolution API, Uazapi and Z-API inboxes.
    provider_config = provider_config.to_h.except(*WhatsappQrSession::QR_SECRET_CONFIG_KEYS) if resource.channel.try(:qr_provider?)
    # The access token, the app secret and the old per-inbox verify token never go in this payload (it is cached in
    # the browser): the page shows only whether they are set, and an administrator fetches one on demand (eye or
    # Copy) from inboxes/:id/whatsapp_secret.
    json.provider_config provider_config.to_h.except('api_key', 'app_secret', 'webhook_verify_token')
    json.api_key_last_digits resource.channel.try(:api_key_last_digits)
    json.app_secret_configured resource.channel.provider_config.to_h['app_secret'].present?
    json.webhook_verify_token_configured Channel::Whatsapp.global_webhook_verify_token.present? if resource.channel.provider == 'whatsapp_cloud'
  end
  if Current.account_user&.administrator? &&
     ChatwootApp.chatwoot_cloud? &&
     (resource.channel.try(:provider_config) || {}).to_h['source'] == 'embedded_signup'
    json.business_management_token_configured resource.channel.try(:business_management_token).present?
  end
  # Embedded signup reconnects through Meta; a manual inbox only when Meta refused its access token (paste a new one).
  meta_token_rejected = resource.channel.try(:meta_token_rejected?) == true
  json.meta_token_rejected meta_token_rejected
  json.reauthorization_required(
    meta_token_rejected ||
    ((resource.channel.try(:provider_config) || {}).to_h['source'] == 'embedded_signup' &&
    resource.channel.try(:reauthorization_required?))
  )
end

## Bandwidth SMS callback authentication
if resource.sms? && Current.account_user&.administrator?
  json.callback_auth_username Channel::Sms::CALLBACK_USERNAME
  json.callback_auth_password resource.channel.secret
  json.callback_auth_enforced resource.channel.callback_auth_enforced
end
