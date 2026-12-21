# frozen_string_literal: true

# Saudação e ausência of an inbox, like WhatsApp Business (aba "Saudação e
# horários" of every inbox). Kept in inboxes.auto_reply_settings:
#
#   away_now              true while the team marked the inbox as away (until turned off)
#   away_message          what the customer receives while away (else the out of office message)
#   periods               [{ 'starts_at' => '2026-12-24T18:00', 'ends_at' => '2026-12-26T08:00', 'message' => '' }]
#                         times of the inbox zone (#auto_reply_time_zone); the message is optional
#   greeting_resend_days  sends the greeting again when the customer writes after this many days without
#                         messages in the conversation (nil: only the first message, as before)
#   ai_informs            when an AI agent answers the conversation, the AI tells the customer that nobody
#                         of the team is there, instead of the automatic away message (default true)
#
# #human_away gives why nobody of the team answers now, with the message and
# until when: away now, then an away period, then outside the business hours.
module InboxAutoReplies
  extend ActiveSupport::Concern

  MAX_PERIODS = 20
  MAX_MESSAGE = 1_000
  MAX_GREETING_RESEND_DAYS = 365
  LOCAL_TIME = /\A\d{4}-\d{2}-\d{2}T\d{2}:\d{2}\z/
  # How far the next opening of the business hours is looked for.
  OPENING_HORIZON_DAYS = 8
  # What the inbox update API accepts in auto_reply_settings.
  PERMITTED = [:away_now, :away_message, :greeting_resend_days, :ai_informs, { periods: [:starts_at, :ends_at, :message] }].freeze

  Away = Struct.new(:reason, :message, :until_time, keyword_init: true)

  included do
    include InboxAutoReplySettings
  end

  def away_now?
    auto_reply_settings['away_now'] == true
  end

  # The greeting and away part of the tab "Saudação e horários", with the "a IA avisa" switch, shows on
  # every inbox that sends messages; a voice inbox (Twilio calls) sends none, so the AI there stays as it was.
  def auto_reply_tab?
    !twilio_voice?
  end

  def ai_informs_away?
    auto_reply_tab? && auto_reply_settings['ai_informs'] != false
  end

  def greeting_resend_days
    auto_reply_settings['greeting_resend_days']
  end

  # Times of the away periods and of the AI notice are read in the zone of the
  # business hours; an inbox that never chose one uses the zone of the account.
  def auto_reply_time_zone
    zone = ActiveSupport::TimeZone[timezone.to_s] if timezone.present? && timezone != 'UTC'
    zone || Crm::AiAgents::Schedule.time_zone(account) || ActiveSupport::TimeZone['UTC']
  end

  # Why nobody of the team answers now, or nil. reason: away_now, period or
  # business_hours; until_time is nil when it is not known (away now).
  def human_away(time = Time.current)
    away_now_status || away_period_status(time) || business_hours_status(time)
  end

  # The away periods saved, as [from, to, message], in the inbox zone.
  def away_periods
    Array(auto_reply_settings['periods']).filter_map do |period|
      from = parse_local_time(period['starts_at'])
      to = parse_local_time(period['ends_at'])
      [from, to, period['message'].to_s] if from && to && to > from
    end
  end

  private

  def away_message_text
    auto_reply_settings['away_message'].presence || out_of_office_message.to_s
  end

  def away_now_status
    Away.new(reason: 'away_now', message: away_message_text, until_time: nil) if away_now?
  end

  def away_period_status(time)
    current = away_periods.select { |from, to, _| from <= time && time < to }
    return if current.empty?

    _, to, message = current.max_by { |_, ends, _| ends }
    Away.new(reason: 'period', message: message.presence || away_message_text,
             until_time: chained_end(to))
  end

  # Periods back to back (or overlapping) read as one: the team returns at the end of the last.
  def chained_end(ends)
    loop do
      later = away_periods.select { |from, to, _| from <= ends && to > ends }.map { |_, to, _| to }.max
      return ends if later.nil?

      ends = later
    end
  end

  def business_hours_status(time)
    return unless working_hours_enabled? && out_of_office?

    Away.new(reason: 'business_hours', message: out_of_office_message.to_s, until_time: next_business_opening(time))
  end

  # The next moment the business hours open, or nil when no day opens.
  def next_business_opening(time)
    zone = ActiveSupport::TimeZone[timezone.to_s] || ActiveSupport::TimeZone['UTC']
    local = time.in_time_zone(zone)
    days = working_hours.index_by(&:day_of_week)
    (0..OPENING_HORIZON_DAYS).each do |offset|
      date = local.to_date + offset
      opening = day_opening(days[date.wday], date, zone)
      return opening if opening && opening > local
    end
    nil
  end

  def day_opening(day, date, zone)
    return if day.nil? || day.closed_all_day?

    hour, minutes = day.open_all_day? ? [0, 0] : [day.open_hour.to_i, day.open_minutes.to_i]
    zone.local(date.year, date.month, date.day, hour, minutes)
  end

  def parse_local_time(text)
    return unless LOCAL_TIME.match?(text.to_s)

    auto_reply_time_zone.strptime(text, '%Y-%m-%dT%H:%M')
  rescue ArgumentError
    nil
  end
end
