# Caps the IMAP sessions one inbox keeps open at the same time, adding up the email fetch and
# the Webmail: providers refuse the sign in of an account that has too many sessions open.
#
# The fetch always gets its session, since the new emails depend on it. The Webmail leaves one
# free for the fetch and is told when the others are taken. Without Redis nothing is limited.
class Imap::ConnectionLimit
  LIMIT = 5
  KEY = 'IMAP::CONNECTIONS::%<inbox_id>d'.freeze
  KEY_TTL = 1.hour.to_i
  FETCH = 'fetch'.freeze
  WEBMAIL = 'webmail'.freeze
  UNLIMITED = 'unlimited'.freeze

  def initialize(inbox)
    @key = format(KEY, inbox_id: inbox.id)
  end

  # Session of the email fetch. It stops counting after `seconds`, in case nobody releases it.
  def take_for_fetch(seconds)
    add(FETCH, seconds)
  rescue StandardError => e
    unlimited(e)
  end

  # Session of a Webmail request, or nil when the inbox has none left.
  def take_for_webmail(seconds)
    slot = add(WEBMAIL, seconds)
    return slot if room_for_webmail?

    release(slot)
    nil
  rescue StandardError => e
    unlimited(e)
  end

  def release(slot)
    Redis::Alfred.with { |redis| redis.zrem(@key, slot) } if slot.present?
  rescue StandardError => e
    unlimited(e)
  end

  private

  def add(kind, seconds)
    slot = "#{kind}:#{SecureRandom.hex(8)}"
    now = Time.current.to_f
    Redis::Alfred.with do |redis|
      redis.zremrangebyscore(@key, '-inf', now)
      redis.zadd(@key, now + seconds, slot)
      redis.expire(@key, KEY_TTL)
    end
    slot
  end

  def room_for_webmail?
    slots = Redis::Alfred.zrangebyscore(@key, Time.current.to_f, '+inf')
    fetches = slots.count { |slot| slot.start_with?(FETCH) }
    slots.size - fetches <= LIMIT - [fetches, 1].max
  end

  def unlimited(error)
    Rails.logger.warn "[IMAP] Connection limit unavailable: #{error.class}"
    UNLIMITED
  end
end
