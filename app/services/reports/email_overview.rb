# Numbers of the "E-mail" report: what came in and went out of the email
# inboxes, how fast the team answers, and what is still waiting for an answer.
#
# Only email inboxes count, without the history imported from a mailbox: the
# same rule as the other reports in "E-mail" mode (Reports::ChannelScope).
#
#   received        incoming emails in the period
#   sent            emails sent in the period (team and automations, no private notes)
#   failed          sent emails that the mail server refused
#   threads         new email conversations in the period
#   first_response  average time to the first answer of a new email conversation (seconds)
#   resolution      average time to resolve an email conversation (seconds)
#   awaiting        email conversations, right now, whose last word is the customer's
#                   (open, pending or snoozed, outside spam and trash)
class Reports::EmailOverview
  PERIODS = [1, 7, 30, 90].freeze
  DEFAULT_PERIOD = 30
  ACTIVE_STATUSES = %w[open pending snoozed].freeze
  HIDDEN_FOLDERS = %w[spam trash].freeze
  MODE = 'email'.freeze
  MAX_AGENTS = 20

  def self.period(value)
    days = Integer(value, exception: false)
    PERIODS.include?(days) ? days : DEFAULT_PERIOD
  end

  # inbox: one email inbox of the account, or nil for all of them.
  def initialize(account:, days: DEFAULT_PERIOD, inbox: nil, time_zone: nil)
    @account = account
    @days = self.class.period(days)
    @inbox = inbox
    @zone = ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
    @since = @days.days.ago
  end

  def perform
    {
      days: @days,
      since: @since.iso8601,
      totals: totals,
      awaiting: awaiting,
      by_inbox: by_inbox,
      by_agent: by_agent,
      daily: daily
    }
  end

  private

  def totals
    first_response = event_stats(events('first_response'))
    resolution = event_stats(events('conversation_resolved'))
    {
      received: received.count,
      sent: sent.count,
      failed: sent.where(status: :failed).count,
      threads: threads.count,
      first_response_avg: first_response[:avg],
      first_response_count: first_response[:count],
      resolution_avg: resolution[:avg],
      resolution_count: resolution[:count]
    }
  end

  def awaiting
    count, oldest = awaiting_conversations.pick(Arel.sql('COUNT(*)'), Arel.sql('MIN(conversations.waiting_since)'))
    { count: count.to_i, oldest_waiting_since: oldest&.utc&.iso8601 }
  end

  def by_inbox
    counts = inbox_counts
    email_inboxes.includes(:channel).order(:name).map do |inbox|
      { id: inbox.id, name: inbox.name, email: inbox.channel.try(:email) }
        .merge(counts.transform_values { |by_inbox| by_inbox[inbox.id] || 0 })
        .merge(first_response_avg: average_by(:inbox_id)[inbox.id]&.round)
    end
  end

  def inbox_counts
    {
      received: received.group(:inbox_id).count,
      sent: sent.group(:inbox_id).count,
      awaiting: awaiting_conversations.group(:inbox_id).count
    }
  end

  # People of the team who answered emails in the period, most answers first.
  def by_agent
    counts = agent_replies.count.sort_by { |user_id, count| [-count, user_id] }.first(MAX_AGENTS).to_h
    return [] if counts.empty?

    threads_by = agent_replies.distinct.count(:conversation_id)
    @account.users.where(id: counts.keys).sort_by { |user| [-counts[user.id], user.id] }.map do |user|
      agent_row(user, replies: counts[user.id], threads: threads_by[user.id] || 0)
    end
  end

  def agent_row(user, replies:, threads:)
    { id: user.id, name: user.available_name, replies: replies, threads: threads,
      first_response_avg: average_by(:user_id)[user.id]&.round }
  end

  def agent_replies
    sent.where(sender_type: 'User').group(:sender_id)
  end

  # Average first response time grouped by inbox_id or user_id.
  def average_by(column)
    @average_by ||= {}
    @average_by[column] ||= events('first_response').group(column).average(:value)
  end

  # Received and sent per day, in the time zone of the person reading.
  def daily
    return [] if @days < 7

    first_day = @zone.today - (@days - 1)
    day = Arel.sql(ActiveRecord::Base.sanitize_sql_array(["date(messages.created_at AT TIME ZONE 'UTC' AT TIME ZONE ?)",
                                                          @zone.tzinfo.name]))
    from = first_day.in_time_zone(@zone)
    received_by = received_messages.where(created_at: from..).group(day).count
    sent_by = sent_messages.where(created_at: from..).group(day).count
    (first_day..@zone.today).map do |date|
      { date: date.iso8601, received: received_by.fetch(date, 0), sent: sent_by.fetch(date, 0) }
    end
  end

  def email_inboxes
    scope = @account.inboxes.where(channel_type: Conversations::ChannelRule::EMAIL_CHANNEL_TYPES)
    @inbox ? scope.where(id: @inbox.id) : scope
  end

  def scoped(relation)
    relation = Reports::ChannelScope.filter(relation, account: @account, mode: MODE)
    @inbox ? relation.where(inbox_id: @inbox.id) : relation
  end

  def messages
    scoped(Message.unscope(:order).where(account_id: @account.id))
  end

  def received_messages
    messages.where(message_type: :incoming)
  end

  def sent_messages
    messages.where(message_type: :outgoing, private: false)
  end

  def received
    received_messages.where(created_at: @since..)
  end

  def sent
    sent_messages.where(created_at: @since..)
  end

  def threads
    scoped(@account.conversations.unscope(:order)).where(created_at: @since..)
  end

  def events(name)
    scoped(ReportingEvent.where(account_id: @account.id, name: name)).where(created_at: @since..)
  end

  def event_stats(relation)
    count, avg = relation.pick(Arel.sql('COUNT(*)'), Arel.sql('AVG(reporting_events.value)'))
    { count: count.to_i, avg: avg&.round }
  end

  def awaiting_conversations
    scoped(@account.conversations.unscope(:order))
      .where(status: ACTIVE_STATUSES)
      .where.not(waiting_since: nil)
      .where(Webmail::ThreadQuery::INCOMING_EXISTS)
      .where.not(id: MailboxThreadState.where(account_id: @account.id, folder: HIDDEN_FOLDERS).select(:conversation_id))
  end
end
