# Single callback URL for every WhatsApp Cloud API number: /webhooks/whatsapp (JMAG Labs fork).
# The inbox, and so the account, comes from each change's value.metadata.phone_number_id.
# The per-number URL (/webhooks/whatsapp/:phone_number) keeps working in Webhooks::WhatsappController.
#
# - GET: Meta's verification. Accepts the verify token of any WhatsApp Cloud inbox of an active account
#   (also while an embedded signup inbox is being reconnected, when Meta checks the URL again).
# - POST: one job per change, each for its own inbox. Unknown or inactive numbers, WAHA and
#   360dialog inboxes are acknowledged with 200 and only logged, so Meta keeps the webhook on.
#   A change is processed only when X-Hub-Signature-256 matches its inbox's app secret
#   (or the installation one); when no change matches, the answer is 401.
class Webhooks::WhatsappUnifiedController < ActionController::API
  include MetaTokenVerifyConcern

  LOG_TAG = '[WHATSAPP_UNIFIED_WEBHOOK]'.freeze

  def verify
    channel = verify_token_channel(params['hub.verify_token'])
    if channel
      Rails.logger.info("#{LOG_TAG} verified account_id=#{channel.account_id} channel_id=#{channel.id}")
      render json: params['hub.challenge']
    else
      render status: :forbidden, json: { error: 'Error; wrong verify token' }
    end
  end

  def process_payload
    unless meta_payload[:object] == 'whatsapp_business_account'
      Rails.logger.warn("#{LOG_TAG} ignored payload object=#{meta_payload[:object].to_s.truncate(50)}")
      return head :ok
    end

    routable = routable_parts
    return head :ok if routable.empty?

    signed = routable.select { |part| signature_accepted?(part.channel) }
    return head :unauthorized if signed.empty?

    (routable - signed).each { |part| log_part('rejected: invalid signature', part) }
    signed.each { |part| enqueue(part) }
    head :ok
  end

  private

  def routable_parts
    Whatsapp::UnifiedWebhookRouter.new(meta_payload).parts.select do |part|
      reason = ignore_reason(part.channel)
      log_part("ignored: #{reason}", part) if reason
      reason.nil?
    end
  end

  def ignore_reason(channel)
    return 'unknown number' if channel.blank?
    return 'not a WhatsApp Cloud inbox' unless channel.provider == 'whatsapp_cloud'
    return 'inactive number' if inactive_number?(channel.phone_number)
    return 'inactive account' unless channel.account&.active?

    'reauthorization required' if embedded_signup_reauthorization?(channel)
  end

  def signature_accepted?(channel)
    secrets = channel_meta_app_secrets(channel)
    return true if meta_signature_matches?([*secrets, installation_app_secret])
    return false unless channel.app_secret_pending? && secrets.blank?

    # Same rule as the per-number route: manual inboxes without an app secret keep receiving.
    Rails.logger.warn("[WHATSAPP_APP_SECRET_PENDING] unverified webhook accepted account_id=#{channel.account_id} " \
                      "channel_id=#{channel.id}")
    true
  end

  def enqueue(part)
    Webhooks::WhatsappEventsJob.perform_later(part.payload.merge(phone_number: part.channel.phone_number))
  end

  def verify_token_channel(token)
    return if token.blank?

    Channel::Whatsapp.where(provider: 'whatsapp_cloud')
                     .where("provider_config->>'webhook_verify_token' = ?", token.to_s)
                     .includes(:account)
                     .find { |channel| channel.account&.active? && !inactive_number?(channel.phone_number) }
  end

  def installation_app_secret
    @installation_app_secret ||= GlobalConfigService.load('WHATSAPP_APP_SECRET', nil)
  end

  def inactive_number?(phone_number)
    @inactive_numbers ||= GlobalConfig.get_value('INACTIVE_WHATSAPP_NUMBERS').to_s.split(',').map(&:strip)
    @inactive_numbers.include?(phone_number)
  end

  # Same rule as Webhooks::WhatsappEventsJob: manual inboxes keep receiving while asked to reconnect.
  def embedded_signup_reauthorization?(channel)
    channel.reauthorization_required? && (channel.provider_config || {}).to_h['source'] == 'embedded_signup'
  end

  # Only ids: no message content or contact data in the log.
  def log_part(reason, part)
    channel = part.channel
    Rails.logger.warn("#{LOG_TAG} #{reason} field=#{part.field.to_s.truncate(40)} " \
                      "account_id=#{channel&.account_id.inspect} channel_id=#{channel&.id.inspect}")
  end
end
