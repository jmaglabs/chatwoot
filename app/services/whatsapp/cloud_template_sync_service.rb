class Whatsapp::CloudTemplateSyncService
  WHATSAPP_API_VERSION = 'v14.0'.freeze
  # Meta's "Invalid WhatsApp account usage" error: the id is a WhatsApp account, not a Messaging account.
  NOT_A_MESSAGING_ACCOUNT_SUBCODE = 2_388_339
  EMPTY_REASONS = [nil, '', 'NONE'].freeze

  def initialize(whatsapp_channel)
    @whatsapp_channel = whatsapp_channel
  end

  def perform
    # ensuring that channels with wrong provider config wouldn't keep trying to sync templates
    @whatsapp_channel.mark_message_templates_updated
    previous_templates = @whatsapp_channel.message_templates
    store_templates(keep_rejected_reasons(fetch_templates, previous_templates))

    # Cache keys have one-second resolution, so refresh once, after an account switch and the new templates are both stored.
    @whatsapp_channel.account.update_cache_key('inbox') if @whatsapp_channel.message_templates != previous_templates
  end

  private

  def store_templates(templates)
    return if templates.blank?

    # rubocop:disable Rails/SkipsModelValidations
    @whatsapp_channel.update_columns(message_templates: templates, message_templates_last_updated: Time.current)
    # rubocop:enable Rails/SkipsModelValidations
  end

  # Meta's list does not say why a template was rejected; the reason came by webhook (JMAG Labs fork).
  def keep_rejected_reasons(templates, previous_templates)
    reasons = stored_rejected_reasons(previous_templates)
    return templates if reasons.empty? || !templates.is_a?(Array)

    templates.map { |template| with_stored_reason(template, reasons) }
  end

  def stored_rejected_reasons(previous_templates)
    Array(previous_templates).each_with_object({}) do |template, found|
      next unless template.is_a?(Hash) && template['rejected_reason'].present?

      found[template['id'].to_s] = template['rejected_reason']
    end
  end

  def with_stored_reason(template, reasons)
    return template unless template.is_a?(Hash) && template['status'].to_s.casecmp?('REJECTED')

    reason = reasons[template['id'].to_s]
    return template if reason.blank? || EMPTY_REASONS.exclude?(template['rejected_reason'])

    template.merge('rejected_reason' => reason)
  end

  def fetch_templates(after: nil)
    response = request_templates(after)
    track_token(response)
    return handle_failure(response, after) unless response.success?

    next_cursor = response.dig('paging', 'cursors', 'after')
    return response['data'] + fetch_templates(after: next_cursor) if next_cursor.present?

    response['data']
  end

  def request_templates(after)
    options = { headers: { 'Authorization' => "Bearer #{@whatsapp_channel.template_access_token}" } }
    options[:query] = { after: after } if after.present?
    HTTParty.get("#{business_account_path}/message_templates", options)
  end

  def handle_failure(response, after)
    # The stored id is no longer a Messaging account, so retry through the one our webhooks arrive on.
    return fetch_templates if after.nil? && not_a_messaging_account?(response) && adopt_webhook_messaging_account

    Rails.logger.warn "[WHATSAPP] Template sync failed for account #{@whatsapp_channel.account_id} " \
                      "inbox #{@whatsapp_channel.inbox&.id}: #{response.code} #{Whatsapp::MetaError.from_response(response).log_details}"
    []
  end

  # Only the inbox access token marks the inbox (a separate template token says nothing about it).
  def track_token(response)
    return unless @whatsapp_channel.template_access_token == @whatsapp_channel.provider_config['api_key']

    Whatsapp::MetaError.track(@whatsapp_channel, response)
  end

  def adopt_webhook_messaging_account
    failed_business_account_id = @whatsapp_channel.provider_config['business_account_id']
    messaging_account_id = @whatsapp_channel.provider_config['webhook_messaging_account_id']
    return false if messaging_account_id.blank? || !phone_number_listed_under?(messaging_account_id)

    @whatsapp_channel.adopt_webhook_messaging_account!(messaging_account_id, replacing: failed_business_account_id)
  end

  # Sending and webhook setup use api_key with the new account, and template sync uses the template token,
  # so both must see this number under it.
  def phone_number_listed_under?(messaging_account_id)
    [@whatsapp_channel.template_access_token, @whatsapp_channel.provider_config['api_key']].uniq.all? do |token|
      phone_number_listed_for_token?(token, messaging_account_id)
    end
  end

  def phone_number_listed_for_token?(token, messaging_account_id)
    phone_numbers = Whatsapp::FacebookApiClient.new(token).fetch_all_phone_numbers(messaging_account_id)
    return true if phone_numbers.any? { |phone| phone['id'] == @whatsapp_channel.provider_config['phone_number_id'].to_s }

    Rails.logger.warn "[WHATSAPP] Business account switch rejected for inbox #{@whatsapp_channel.inbox&.id}: number not under #{messaging_account_id}"
    false
  rescue RuntimeError => e
    Rails.logger.warn "[WHATSAPP] Business account switch rejected for inbox #{@whatsapp_channel.inbox&.id}: #{e.message}"
    false
  end

  def not_a_messaging_account?(response)
    error_body(response)&.dig('error_subcode') == NOT_A_MESSAGING_ACCOUNT_SUBCODE
  end

  # https://developers.facebook.com/docs/whatsapp/cloud-api/support/error-codes/#sample-response
  def error_body(response)
    response.parsed_response['error'] if response.parsed_response.is_a?(Hash)
  end

  def business_account_path
    "#{api_base_path}/#{WHATSAPP_API_VERSION}/#{@whatsapp_channel.provider_config['business_account_id']}"
  end

  def api_base_path
    ENV.fetch('WHATSAPP_CLOUD_BASE_URL', 'https://graph.facebook.com')
  end
end
