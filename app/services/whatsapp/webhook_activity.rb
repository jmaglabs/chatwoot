# Remembers, for each WhatsApp Cloud inbox, the last webhook Meta delivered and the last one refused (JMAG Labs fork).
# Shown in Settings › Inbox › Conexão e segurança › Verificar webhook.
#
# Only times, the event field and a reason code are kept, in one Redis hash with an expiry; never the content.
# The times of the refusals of the last 24 hours go to a sorted set, to tell an old refusal (fixed since, e.g. the
# secret was changed) from refusals that keep coming between accepted webhooks (another Meta app calls the same
# address with another secret). A Redis failure is only logged: it must never change the answer given to Meta.
class Whatsapp::WebhookActivity
  TTL = 30.days
  RECENT_WINDOW = 24.hours
  MAX_RECENT = 1000
  # Refusals that came right after an accepted webhook, this many times in RECENT_WINDOW, mean two senders at once.
  INTERLEAVED_SWITCHES = 2
  # Why a webhook of this inbox was not processed (Webhooks::WhatsappUnifiedController).
  REFUSAL_REASONS = %w[invalid_signature app_secret_missing reauthorization_required inactive_number inactive_account].freeze
  # For invalid_signature: the header came without a sha256 signature, or it was signed with another secret.
  REFUSAL_DETAILS = %w[secret_mismatch signature_missing].freeze
  FIELDS = %w[ok_at ok_field ok_signed error_at error_reason error_field error_detail error_count].freeze

  def initialize(channel)
    @channel = channel
  end

  # signed: false when the inbox still has no app secret and the webhook was accepted without checking it.
  def record_accepted(field, signed: true)
    write({ 'ok_at' => Time.current.iso8601, 'ok_field' => field.to_s.first(40), 'ok_signed' => signed ? '1' : '0' },
          reset_count: true)
  end

  def record_refused(reason, field, detail: nil)
    return unless REFUSAL_REASONS.include?(reason)

    switch = after_accepted?
    values = { 'error_at' => Time.current.iso8601, 'error_reason' => reason, 'error_field' => field.to_s.first(40),
               'error_detail' => REFUSAL_DETAILS.include?(detail) ? detail : '' }
    write(values, count: true)
    log_refusal(switch)
  end

  def read
    values = Redis::Alfred.hmget(key, FIELDS)
    ok_at, ok_field, ok_signed, error_at, error_reason, error_field, error_detail, error_count = values
    last_event = ok_at.present? ? { at: ok_at, field: ok_field, signed: ok_signed != '0' } : nil
    last_failure = (failure(error_at, error_reason, error_field, error_detail, error_count) if error_at.present?)
    { last_event: last_event, last_failure: last_failure && with_recent(last_failure, last_event) }
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_WEBHOOK_ACTIVITY] could not read (#{e.class.name})")
    { last_event: nil, last_failure: nil }
  end

  private

  # count: refusals in a row since the last accepted webhook (reset_count clears it).
  def write(values, count: false, reset_count: false)
    Redis::Alfred.pipelined do |pipeline|
      pipeline.hset(key, values)
      pipeline.hincrby(key, 'error_count', 1) if count
      pipeline.hdel(key, 'error_count') if reset_count
      pipeline.expire(key, TTL.to_i)
    end
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_WEBHOOK_ACTIVITY] could not write (#{e.class.name})")
  end

  # A refusal that comes after an accepted webhook (none in between) is a switch from working to refused.
  def after_accepted?
    ok_at, error_count = Redis::Alfred.hmget(key, %w[ok_at error_count])
    ok_at.present? && error_count.to_i.zero?
  rescue Redis::BaseError
    false
  end

  def log_refusal(switch)
    now = Time.current.to_f
    member = "#{switch ? 's' : 'r'}:#{now}:#{SecureRandom.hex(4)}"
    Redis::Alfred.with { |conn| conn.pipelined { |pipeline| trim_recent(pipeline, now, member) } }
  rescue Redis::BaseError => e
    Rails.logger.warn("[WHATSAPP_WEBHOOK_ACTIVITY] could not write (#{e.class.name})")
  end

  def trim_recent(pipeline, now, member)
    rkey = recent_key
    pipeline.zadd(rkey, now, member)
    pipeline.zremrangebyscore(rkey, '-inf', now - RECENT_WINDOW.to_i)
    pipeline.zremrangebyrank(rkey, 0, -(MAX_RECENT + 1))
    pipeline.expire(rkey, RECENT_WINDOW.to_i + 1.hour.to_i)
  end

  # recent_count: refusals in the last 24 hours (at least the last one when it is that recent).
  # status: current (no accepted webhook after it), interleaved (refusals keep coming between accepted webhooks)
  # or resolved (an accepted webhook came after it).
  def with_recent(last_failure, last_event)
    members = Redis::Alfred.with { |conn| conn.zrangebyscore(recent_key, RECENT_WINDOW.ago.to_f, '+inf') }
    count = members.size
    count = 1 if count.zero? && parse_time(last_failure[:at])&.after?(RECENT_WINDOW.ago)
    switches = members.count { |member| member.start_with?('s:') }
    last_failure.merge(recent_count: count, status: failure_status(last_failure, last_event, switches))
  end

  def failure_status(last_failure, last_event, switches)
    failed_at = parse_time(last_failure[:at])
    accepted_at = parse_time(last_event&.dig(:at))
    return 'current' if accepted_at.nil? || (failed_at && failed_at > accepted_at)
    return 'interleaved' if switches >= INTERLEAVED_SWITCHES

    'resolved'
  end

  def parse_time(value)
    Time.zone.parse(value.to_s)
  rescue ArgumentError
    nil
  end

  def failure(at, reason, field, detail, count)
    { at: at, reason: reason, field: field, detail: detail.presence, count: count.to_i.positive? ? count.to_i : nil }.compact
  end

  def key
    format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: @channel.id)
  end

  def recent_key
    format(Redis::Alfred::WHATSAPP_WEBHOOK_REFUSALS, channel_id: @channel.id)
  end
end
