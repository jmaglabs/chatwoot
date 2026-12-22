# Single callback URL for every WhatsApp Cloud API number: /webhooks/whatsapp (JMAG Labs fork).
# The inbox, and so the account, comes from each change's value.metadata.phone_number_id.
# The per-number URL (/webhooks/whatsapp/:phone_number) now answers 410 Gone for WhatsApp Cloud numbers.
#
# - GET: Meta's verification. Accepts only the verify token set in Super Admin (WHATSAPP_WEBHOOK_VERIFY_TOKEN),
#   the same for every number; without it the check fails with 403.
# - POST: one job per change, each for its own inbox. Unknown or inactive numbers, WAHA and
#   360dialog inboxes are acknowledged with 200 and only logged, so Meta keeps the webhook on.
#   A change is processed only when X-Hub-Signature-256 matches its inbox's app secret
#   (or the installation one); when no change matches, the answer is 401, so Meta sends it again.
# - The exception is a copy: another Meta app subscribed to the same WhatsApp account sends the same events with
#   its own signature. When this inbox already accepted the same content with a valid signature, the answer is 200
#   and nothing is processed (Whatsapp::AcceptedWebhookRegistry).
# - The time of the last accepted and of the last refused webhook of each inbox is kept for the
#   "Verificar webhook" check of the inbox settings (Whatsapp::WebhookActivity).
# - Template, account, limit and marketing choice events (Webhooks::WhatsappAccountEventsJob) always need a
#   signature: an inbox without an app secret ignores them.
class Webhooks::WhatsappUnifiedController < ActionController::API
  include MetaTokenVerifyConcern

  LOG_TAG = '[WHATSAPP_UNIFIED_WEBHOOK]'.freeze

  def verify
    global_token = Channel::Whatsapp.global_webhook_verify_token
    if global_token.blank?
      Rails.logger.warn("#{LOG_TAG} verification refused: no webhook verify token set in Super Admin " \
                        "(#{Channel::Whatsapp::GLOBAL_WEBHOOK_VERIFY_TOKEN_CONFIG})")
      return render status: :forbidden, json: { error: 'Error; webhook verify token not configured' }
    end

    if ActiveSupport::SecurityUtils.secure_compare(params['hub.verify_token'].to_s, global_token)
      Rails.logger.info("#{LOG_TAG} verified")
      render json: params['hub.challenge']
    else
      Rails.logger.warn("#{LOG_TAG} verification refused: wrong verify token")
      render status: :forbidden, json: { error: 'Error; wrong verify token' }
    end
  end

  def process_payload
    unless meta_payload[:object] == 'whatsapp_business_account'
      Rails.logger.warn("#{LOG_TAG} ignored payload object=#{meta_payload[:object].to_s.truncate(50)}")
      return acknowledge
    end

    routable = routable_parts
    return acknowledge(@ignore_reason) if routable.empty?

    signed = routable.select { |part| signature_accepted?(part.channel) }
    return answer_without_signature(routable) if signed.empty?

    (routable - signed).each { |part| refuse(part, 'invalid_signature') }
    signed.each { |part| accept(part) }
    head :ok
  end

  private

  def acknowledge(reason = nil)
    InboundWebhooks::Reason.note(request.env, reason || 'unused_event')
    head :ok
  end

  def answer_without_signature(parts)
    if parts.all? { |part| accepted_webhooks.accepted?(part) }
      parts.each { |part| log_part('ignored: copy from another Meta app', part) }
      return acknowledge('repeated_from_other_app')
    end

    parts.each { |part| note_refusal(part, 'invalid_signature') unless accepted_webhooks.accepted?(part) }
    InboundWebhooks::Reason.note(request.env, 'invalid_app_signature')
    head :unauthorized
  end

  # Remembered only after the job is queued and only with a valid signature: an inbox that still receives
  # without an app secret never vouches for a later copy.
  def accept(part)
    enqueue(part)
    signed = signature_valid?(part.channel)
    accepted_webhooks.remember(part) if signed
    Whatsapp::WebhookActivity.new(part.channel).record_accepted(part.field, signed: signed)
  end

  def refuse(part, reason)
    log_part("rejected: #{reason.tr('_', ' ')}", part)
    note_refusal(part, reason)
  end

  def note_refusal(part, reason)
    return if part.channel.blank?

    detail = signature_refusal_detail if reason == 'invalid_signature'
    Whatsapp::WebhookActivity.new(part.channel).record_refused(reason, part.field, detail: detail)
  end

  # Only which kind of mismatch, shown in "Verificar webhook"; neither the header nor any secret is kept.
  def signature_refusal_detail
    signature = request.headers[META_SIGNATURE_HEADER]
    signature.to_s.start_with?(META_SIGNATURE_PREFIX) ? 'secret_mismatch' : 'signature_missing'
  end

  def accepted_webhooks
    @accepted_webhooks ||= Whatsapp::AcceptedWebhookRegistry.new
  end

  def routable_parts
    Whatsapp::UnifiedWebhookRouter.new(meta_payload).parts.select do |part|
      reason = ignore_reason(part.channel) || connection_ignore_reason(part)
      @ignore_reason ||= reason
      if reason
        log_part("ignored: #{reason.tr('_', ' ')}", part)
        note_refusal(part, reason)
      end
      reason.nil?
    end
  end

  def ignore_reason(channel)
    return 'unknown_number' if channel.blank?
    return 'not_cloud_inbox' unless channel.provider == 'whatsapp_cloud'
    return 'inactive_number' if inactive_number?(channel.phone_number)

    'inactive_account' unless channel.account&.active?
  end

  # An inbox that lost the connection still gets these events: a block is often the reason, and Meta does
  # not send a customer's "stop" again.
  def connection_ignore_reason(part)
    if Webhooks::WhatsappAccountEventsJob::FIELDS.include?(part.field)
      'app_secret_missing' if app_secret_missing?(part.channel) && !signature_valid?(part.channel)
    elsif embedded_signup_reauthorization?(part.channel)
      'reauthorization_required'
    end
  end

  def app_secret_missing?(channel)
    channel.app_secret_pending? && channel_meta_app_secrets(channel).blank?
  end

  def signature_valid?(channel)
    meta_signature_matches?([*channel_meta_app_secrets(channel), installation_app_secret])
  end

  def signature_accepted?(channel)
    return true if signature_valid?(channel)
    return false unless app_secret_missing?(channel)

    # Same rule as the per-number route: manual inboxes without an app secret keep receiving.
    Rails.logger.warn("[WHATSAPP_APP_SECRET_PENDING] unverified webhook accepted account_id=#{channel.account_id} " \
                      "channel_id=#{channel.id}")
    true
  end

  def enqueue(part)
    if Webhooks::WhatsappAccountEventsJob::FIELDS.include?(part.field)
      return Webhooks::WhatsappAccountEventsJob.perform_later(part.channel.id, part.payload.to_h)
    end

    Webhooks::WhatsappEventsJob.perform_later(part.payload.merge(phone_number: part.channel.phone_number))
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
