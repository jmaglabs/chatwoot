# Numbers of the panel at the top of the Caixa de Entrada, for the current
# user in one account. Every number uses the same NotificationFinder filter
# that the list applies when its card is clicked, so the card and the
# filtered list always agree. Snoozed notifications stay out, as in the list.
# The cards that open another page are in Notification::InboxSummaryCards.
class Notification::InboxSummaryService
  WAITING_BUCKETS = [
    ['under_1h', 0, 1.hour],
    ['1h_4h', 1.hour, 4.hours],
    ['4h_24h', 4.hours, 24.hours],
    ['over_24h', 24.hours, nil]
  ].freeze

  def initialize(user, account, params = {})
    @user = user
    @account = account
    @timezone = params[:timezone].to_s
  end

  def perform
    {
      unread: unread_summary,
      assigned_to_me: conversation_count(assigned_to_me: true),
      waiting: waiting_summary,
      followups_today: conversation_count(reasons: ['followup_today']),
      volume: { last_24h: volume(:hour, 24.hours), last_7d: volume(:day, 7.days) },
      **Notification::InboxSummaryCards.new(user, account, time_zone).perform
    }
  end

  private

  attr_reader :user, :account

  def unread_summary
    {
      total: finder({}).unread_count,
      conversations: finder(channel: 'conversation').count,
      emails: finder(channel: 'email').count,
      mentions: finder(reasons: ['mention']).count
    }
  end

  def waiting_summary
    now = Time.current
    since = Conversation.where(account_id: account.id, id: finder_with_read(reasons: ['waiting']).conversation_ids).pluck(:waiting_since)
    ages = since.map { |time| now - time }
    {
      count: since.size,
      oldest_since: since.min&.iso8601,
      buckets: WAITING_BUCKETS.map do |key, from, to|
        { key: key, count: ages.count { |age| age >= from && (to.nil? || age < to) } }
      end
    }
  end

  def conversation_count(filters)
    finder_with_read(filters).conversation_ids.size
  end

  # Notifications that arrived per hour (last 24 h) or per day (last 7 days),
  # snoozed ones included: it is how much reached the user.
  def volume(period, length)
    now = Time.current.in_time_zone(time_zone)
    start = period == :hour ? (now - length).beginning_of_hour : (now - length + 1.day).beginning_of_day
    user.notifications.where(account_id: account.id)
        .group_by_period(period, :created_at, range: start..now, time_zone: time_zone)
        .count
        .map { |time, count| { at: time.iso8601, count: count } }
  end

  def finder(filters)
    NotificationFinder.new(user, account, filters.merge(timezone: @timezone).with_indifferent_access)
  end

  def finder_with_read(filters)
    finder(filters.merge(includes: ['read']))
  end

  def time_zone
    ActiveSupport::TimeZone[@timezone] || Time.zone
  end
end
