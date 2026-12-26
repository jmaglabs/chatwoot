# Numbers of the panel at the top of the Caixa de Entrada, for the current
# user in one account. Each card uses the filter of the list it opens, so the
# card and the list always agree:
# - Conversas, Aguardando resposta and Atribuídas a mim count conversations
#   (ConversationFinder, the conversations the person can see), not
#   notifications: imported threads, and those of colleagues, create no
#   notification for the person but still need someone.
# - E-mails, Menções and Follow-ups count the person's notifications
#   (NotificationFinder); snoozed ones stay out, as in the list.
# - Não lidas adds up Conversas, E-mails and Menções.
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
      assigned_to_me: conversations(status: team_status).answered_by(user).count,
      waiting: waiting_summary,
      followups_today: conversation_count(reasons: ['followup_today']),
      volume: { last_24h: volume(:hour, 24.hours), last_7d: volume(:day, 7.days) },
      **Notification::InboxSummaryCards.new(user, account, time_zone).perform
    }
  end

  private

  attr_reader :user, :account

  # Conversas: a customer message after the last time the team saw the
  # thread, in any status (the list opens with "Todas" and "Não lidas").
  def unread_summary
    counts = {
      conversations: conversations(status: 'all', unread_only: 'true').count,
      emails: finder(channel: 'email').count,
      mentions: finder(reasons: ['mention']).count
    }
    { total: counts.values.sum, **counts }
  end

  def team_status
    Conversations::PendingRule.enabled?(account) ? Conversations::PendingRule::ACTIVE_FILTER : 'open'
  end

  # Open conversations whose last public message is from the customer.
  def waiting_summary
    now = Time.current
    since = Conversations::WaitingForReply.since(conversations(status: team_status, conversation_type: 'waiting'))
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

  # The conversations of a list of the Conversas page, before its assignee
  # tab: what the person can see, chat channels only, no WhatsApp groups.
  def conversations(params)
    previous_account = Current.account
    Current.account = account
    ConversationFinder.new(user, params.with_indifferent_access).perform_scope.unscope(:order)
  ensure
    Current.account = previous_account
  end

  def finder_with_read(filters)
    finder(filters.merge(includes: ['read']))
  end

  def time_zone
    ActiveSupport::TimeZone[@timezone] || Time.zone
  end
end
