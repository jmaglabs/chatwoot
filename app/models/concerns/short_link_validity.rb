# When a short link stops opening: someone turns it off, a date comes (expires_at) or it gets a
# number of clicks (max_clicks). Without a date and without a limit, a link that is on has no end.
#
# The link says when each rule is checked, with its other validations: expiry_read, expiry_ahead,
# click_limit_read and click_limit_ahead.
module ShortLinkValidity
  extend ActiveSupport::Concern

  STATES = %w[on off expired limit_reached].freeze
  MAX_CLICKS = 1_000_000_000
  # The link still has a click to give: it has no limit, or is below it.
  CLICKS_LEFT = 'max_clicks IS NULL OR clicks_count < max_clicks'.freeze

  included do
    scope :not_expired, ->(now = Time.current) { where('expires_at IS NULL OR expires_at > ?', now) }
    scope :in_state, lambda { |state, now = Time.current|
      case state.to_s
      when 'on' then where(active: true).not_expired(now).where(CLICKS_LEFT)
      when 'off' then where(active: false)
      when 'expired' then where(active: true).where(expires_at: ..now)
      when 'limit_reached' then where(active: true).not_expired(now).where.not(CLICKS_LEFT)
      else all
      end
    }
  end

  class_methods do
    # Counts one click of the link, in a single command that also checks the limit: openings at the
    # same moment never go past it. Says whether the link had a click to give.
    def take_click(id, now = Time.current)
      where(id: id).where(CLICKS_LEFT).update_all(['clicks_count = clicks_count + 1, last_clicked_at = ?', now]).positive? # rubocop:disable Rails/SkipsModelValidations
    end
  end

  # The validity as the API receives it: a date in ISO 8601, or nothing. Never a guess.
  def expires_at=(value)
    @expiry_unread = false
    super(read_expiry(value))
  rescue ArgumentError
    @expiry_unread = true
    super(nil)
  end

  # The limit of clicks as the API receives it: a whole number from 1 to MAX_CLICKS, or nothing.
  # Never a guess either.
  def max_clicks=(value)
    @click_limit_unread = false
    super(read_click_limit(value))
  rescue ArgumentError
    @click_limit_unread = true
    super(nil)
  end

  # Read again, the link forgets the date and the limit that were refused, like all that was not saved.
  def reload(*)
    @expiry_unread = @click_limit_unread = false
    super
  end

  def expired?(now = Time.current)
    expires_at.present? && expires_at <= now
  end

  def limit_reached?
    max_clicks.present? && clicks_count >= max_clicks
  end

  def state
    return 'off' unless active
    return 'expired' if expired?

    limit_reached? ? 'limit_reached' : 'on'
  end

  private

  # A time as it is, nothing for an empty text, and only ISO 8601 for any other text.
  def read_expiry(value)
    return value if value.nil? || value.acts_like?(:time)
    return nil if value.is_a?(String) && value.strip.empty?

    time = Time.zone.iso8601(value.is_a?(String) ? value.strip : nil)
    raise ArgumentError, 'year out of range' unless time.year.between?(1, 9_999)

    time
  end

  # Nothing for an empty text, and only a whole number within the limits for anything else.
  def read_click_limit(value)
    return nil if value.nil? || (value.is_a?(String) && value.strip.empty?)

    number = whole_number(value)
    raise ArgumentError, 'not a limit of clicks' unless number&.between?(1, MAX_CLICKS)

    number
  end

  # A number without a fraction, or a text with digits only. Nothing else is read as a number.
  def whole_number(value)
    case value
    when Integer then value
    when Float then value.to_i if value.finite? && (value % 1).zero?
    when String then value.strip.to_i if value.strip.match?(/\A[0-9]{1,10}\z/)
    end
  end

  def expiry_read
    errors.add(:expires_at, error(:expires_invalid)) if @expiry_unread
  end

  def expiry_ahead
    errors.add(:expires_at, error(:expires_past)) unless expires_at.future?
  end

  def click_limit_read
    errors.add(:max_clicks, error(:max_clicks_invalid)) if @click_limit_unread
  end

  # A new limit is above the clicks the link already has: to close a link now, it is turned off.
  def click_limit_ahead
    errors.add(:max_clicks, error(:max_clicks_reached)) unless max_clicks > clicks_count
  end
end
