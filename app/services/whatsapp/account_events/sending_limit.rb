# phone_number_quality_update and business_capability_update: how many customers the business may
# start a conversation with in 24 hours. Meta announces the same change in both, so they share one
# notice. The limit comes as a tier (TIER_2K) or as a number, -1 for no limit.
class Whatsapp::AccountEvents::SendingLimit < Whatsapp::AccountEvents::BaseHandler
  SUBJECT = 'account:sending_limit'.freeze
  LIMIT_KEYS = %i[max_daily_conversations_per_business current_limit max_daily_conversation_per_phone].freeze

  def self.normalize(raw)
    text = raw.to_s.upcase
    return 'unlimited' if text.end_with?('UNLIMITED') || text == '-1'

    match = text.match(/\A(?:TIER_)?(\d+)(K?)\z/)
    (match[1].to_i * (match[2].present? ? 1000 : 1)).to_s if match
  end

  def perform
    record if limit && notifiable?
    sync_health
  end

  private

  def record
    changed = previous_limit != limit # the first known limit is not a change to warn about
    notifier.record(subject: SUBJECT, kind: lowered? ? 'sending_limit_lowered' : 'sending_limit_changed', state: limit,
                    active: previous_limit.present? && changed, data: { limit: limit, previous_limit: previous_limit })
  end

  # The second webhook of the same change must not replace the notice ("from 250 to 250").
  def notifiable?
    known_limit != limit
  end

  def limit
    @limit ||= LIMIT_KEYS.filter_map { |key| self.class.normalize(value[key]) }.first
  end

  def previous_limit
    @previous_limit ||= self.class.normalize(value[:old_limit]) || known_limit ||
                        self.class.normalize(channel.phone_number_health.to_h['messaging_limit_tier'])
  end

  # Read once: the other webhook of the same change can save its notice in the meantime.
  def known_limit
    return @known_limit if defined?(@known_limit)

    @known_limit = notifier.current_state(SUBJECT)
  end

  def lowered?
    return false if previous_limit.nil? || limit == 'unlimited'

    previous_limit == 'unlimited' || limit.to_i < previous_limit.to_i
  end
end
