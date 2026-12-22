# Remembers, for each WhatsApp Cloud inbox, the last webhook Meta delivered and the last one refused (JMAG Labs fork).
# Shown in Settings › Inbox › Conexão e segurança › Verificar webhook.
#
# Only times, the event field and a reason code are kept, in one Redis hash with an expiry; never the content.
# A Redis failure is only logged: it must never change the answer given to Meta.
class Whatsapp::WebhookActivity
  TTL = 30.days
  # Why a webhook of this inbox was not processed (Webhooks::WhatsappUnifiedController).
  REFUSAL_REASONS = %w[invalid_signature app_secret_missing reauthorization_required inactive_number inactive_account].freeze

  def initialize(channel)
    @channel = channel
  end

  # signed: false when the inbox still has no app secret and the webhook was accepted without checking it.
  def record_accepted(field, signed: true)
    write('ok_at' => Time.current.iso8601, 'ok_field' => field.to_s.first(40), 'ok_signed' => signed ? '1' : '0')
  end

  def record_refused(reason, field)
    return unless REFUSAL_REASONS.include?(reason)

    write('error_at' => Time.current.iso8601, 'error_reason' => reason, 'error_field' => field.to_s.first(40))
  end

  def read
    values = Redis::Alfred.hmget(key, %w[ok_at ok_field ok_signed error_at error_reason error_field])
    ok_at, ok_field, ok_signed, error_at, error_reason, error_field = values
    {
      last_event: ok_at.present? ? { at: ok_at, field: ok_field, signed: ok_signed != '0' } : nil,
      last_failure: error_at.present? ? { at: error_at, reason: error_reason, field: error_field } : nil
    }
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_WEBHOOK_ACTIVITY] could not read (#{e.class.name})")
    { last_event: nil, last_failure: nil }
  end

  private

  def write(values)
    Redis::Alfred.pipelined do |pipeline|
      pipeline.hset(key, values)
      pipeline.expire(key, TTL.to_i)
    end
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_WEBHOOK_ACTIVITY] could not write (#{e.class.name})")
  end

  def key
    format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: @channel.id)
  end
end
