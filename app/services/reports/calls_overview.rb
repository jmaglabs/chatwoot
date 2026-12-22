# Numbers of the "Ligações" report: the voice calls of the account, WhatsApp (WhatsappVoiceCall,
# Meta Calling API) and "Ligação (Twilio)" inboxes (TwilioVoiceCall), counted by when the call started.
# Both tables use the same status names; they are read together as one `whatsapp_voice_calls` relation.
#
#   totals    calls in the period, received and made, answered, missed (nobody
#             answered), rejected and failed, answer rate (answered calls that
#             ended over the calls that ended; a call in progress already has
#             answered_at, so it stays out of both), average and total talk
#             time; live_now are calls ringing or in progress right now
#   inbound / outbound
#             the same split for received and made calls
#   agents    per agent who took or made calls (first MAX_AGENTS by calls)
#   daily     received, made and missed calls per day
#   menu_options
#             "Menu de atendimento" of the Twilio inboxes: received calls per path of keys ("1 · Vendas › 2 · Suporte",
#             nil when the customer chose nothing), with answered, missed, voicemail and forwarded (first MAX_MENU_ROWS)
#   ever      false when the account never had a call (the page explains how to
#             turn calls on instead of showing zeros)
class Reports::CallsOverview
  PERIODS = Reports::SalesOverview::PERIODS
  DEFAULT_PERIOD = Reports::SalesOverview::DEFAULT_PERIOD
  MAX_AGENTS = 20
  MAX_MENU_ROWS = 20
  CALL_COLUMNS = %w[id account_id inbox_id agent_id direction status answered_at duration_seconds created_at].freeze
  ENDED_STATUSES = WhatsappVoiceCall::STATUSES - WhatsappVoiceCall::LIVE_STATUSES

  def initialize(account:, days: DEFAULT_PERIOD, time_zone: nil)
    @account = account
    @days = Reports::SalesOverview.period(days)
    @zone = ActiveSupport::TimeZone[time_zone.to_s] || ActiveSupport::TimeZone['UTC']
    @since = @days.days.ago
  end

  def perform
    {
      days: @days,
      since: @since.iso8601,
      ever: account_calls.exists?,
      totals: totals,
      inbound: split(calls.inbound),
      outbound: split(calls.outbound),
      agents: agent_rows,
      daily: daily,
      menu_options: menu_options
    }
  end

  private

  def totals
    by_status = calls.group(:status).count
    answered = answered_calls.count
    {
      calls: by_status.values.sum, inbound: calls.inbound.count, outbound: calls.outbound.count, answered: answered,
      missed: by_status.fetch('missed', 0), rejected: by_status.fetch('rejected', 0), failed: by_status.fetch('failed', 0),
      answer_rate: answer_rate(by_status), live_now: account_calls.live.count
    }.merge(talk_time)
  end

  # Answered calls that ended over the calls that ended: a call in progress
  # already has answered_at and stays out of both.
  def answer_rate(by_status)
    percentage(answered_calls.where(status: ENDED_STATUSES).count, by_status.slice(*ENDED_STATUSES).values.sum)
  end

  def talk_time
    { avg_duration: talked.average(:duration_seconds)&.to_f&.round, total_duration: talked.sum(:duration_seconds).to_i }
  end

  def split(scope)
    by_status = scope.group(:status).count
    {
      calls: by_status.values.sum,
      answered: scope.where.not(answered_at: nil).count,
      missed: by_status.fetch('missed', 0),
      rejected: by_status.fetch('rejected', 0)
    }
  end

  # Who answered a received call or made a call. A removed user has no name
  # any more and is left out.
  def agent_rows
    with_agent = calls.where.not(agent_id: nil).group(:agent_id)
    counts = with_agent.count
    return [] if counts.empty?

    stats = agent_stats(with_agent)
    rows = User.where(id: counts.keys).pluck(:id, :name, :display_name).map do |id, name, display_name|
      agent_row(stats, id, display_name.presence || name, counts[id])
    end
    rows.sort_by { |row| [-row[:calls], row[:name].to_s.downcase, row[:id]] }.first(MAX_AGENTS)
  end

  def agent_stats(with_agent)
    answered = with_agent.where.not(answered_at: nil)
    timed = answered.where('duration_seconds > 0')
    { answered: answered.count, outbound: with_agent.where(direction: 'outbound').count,
      total_duration: timed.sum(:duration_seconds), timed: timed.count }
  end

  def agent_row(stats, id, name, calls)
    total = stats[:total_duration][id].to_i
    { id: id, name: name, calls: calls, answered: stats[:answered].fetch(id, 0), outbound: stats[:outbound].fetch(id, 0),
      total_duration: total, avg_duration: average(total, stats[:timed][id]) }
  end

  def daily
    first_day = @zone.today - (@days - 1)
    by_day = account_calls.where(created_at: first_day.in_time_zone(@zone)..).group(day_of('whatsapp_voice_calls.created_at'))
    inbound = by_day.where(direction: 'inbound').count
    outbound = by_day.where(direction: 'outbound').count
    missed = by_day.where(status: 'missed').count
    (first_day..@zone.today).map do |date|
      { date: date.iso8601, inbound: inbound.fetch(date, 0), outbound: outbound.fetch(date, 0), missed: missed.fetch(date, 0) }
    end
  end

  def menu_options
    rows = menu_calls.pluck(Arel.sql("details->'menu'->'choices'"), Arel.sql("details->'menu'->>'outcome'"), :status, :answered_at)
    grouped = rows.group_by { |choices, *| menu_path(choices) }
    grouped.map { |path, calls| menu_row(path, calls) }
           .sort_by { |row| [-row[:calls], row[:path] ? 0 : 1, row[:path].to_s.downcase] }.first(MAX_MENU_ROWS)
  end

  def menu_calls
    TwilioVoiceCall.where(account_id: @account.id, direction: 'inbound', created_at: @since..).where("details ? 'menu'")
  end

  def menu_path(choices)
    choices = choices.is_a?(String) ? JSON.parse(choices) : choices
    return if choices.blank?

    Array(choices).map { |choice| "#{choice['digit']} · #{choice['label']}" }.join(' › ')
  end

  def menu_row(path, calls)
    outcomes = calls.map(&:second)
    { path: path, calls: calls.size, answered: calls.count { |call| call.fourth.present? },
      missed: calls.count { |call| call.third == 'missed' }, voicemail: outcomes.count('voicemail'),
      forwarded: outcomes.count('forwarded') }
  end

  def day_of(column)
    Arel.sql(ActiveRecord::Base.sanitize_sql_array(["date(#{column} AT TIME ZONE 'UTC' AT TIME ZONE ?)", @zone.tzinfo.name]))
  end

  def account_calls
    WhatsappVoiceCall.from("#{all_calls_sql} AS whatsapp_voice_calls")
  end

  def all_calls_sql
    columns = CALL_COLUMNS.join(', ')
    account_id = @account.id.to_i
    "(SELECT #{columns} FROM whatsapp_voice_calls WHERE account_id = #{account_id} " \
      "UNION ALL SELECT #{columns} FROM twilio_voice_calls WHERE account_id = #{account_id})"
  end

  def calls
    @calls ||= account_calls.where(created_at: @since..)
  end

  def answered_calls
    calls.where.not(answered_at: nil)
  end

  # Answered calls whose length is known (Meta or the agent's hang-up sets it).
  def talked
    answered_calls.where('duration_seconds > 0')
  end

  def average(total, count)
    return nil if total.to_i.zero? || count.to_i.zero?

    (total.to_f / count).round
  end

  def percentage(part, total)
    return nil if total.to_i.zero?

    (part.to_f * 100 / total).round(1)
  end
end
