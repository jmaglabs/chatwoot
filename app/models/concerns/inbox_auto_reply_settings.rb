# frozen_string_literal: true

# Cleans and checks inboxes.auto_reply_settings before saving (see InboxAutoReplies).
module InboxAutoReplySettings
  extend ActiveSupport::Concern

  included do
    before_validation :normalize_auto_reply_settings
    validate :auto_reply_settings_valid
  end

  private

  def normalize_auto_reply_settings
    settings = (auto_reply_settings.presence || {}).to_h.stringify_keys
    self.auto_reply_settings = {
      'away_now' => ActiveModel::Type::Boolean.new.cast(settings['away_now']) == true,
      'away_message' => settings['away_message'].to_s.strip,
      'periods' => Array(settings['periods']).map { |period| normalize_period(period) },
      'greeting_resend_days' => settings['greeting_resend_days'].presence && settings['greeting_resend_days'].to_s.to_i,
      'ai_informs' => ActiveModel::Type::Boolean.new.cast(settings.fetch('ai_informs', true)) != false
    }
  end

  def normalize_period(period)
    period = period.respond_to?(:to_unsafe_h) ? period.to_unsafe_h : period.to_h
    period = period.stringify_keys
    { 'starts_at' => period['starts_at'].to_s.strip, 'ends_at' => period['ends_at'].to_s.strip,
      'message' => period['message'].to_s.strip }
  end

  def auto_reply_settings_valid
    settings = auto_reply_settings
    add_auto_reply_error(:away_message_long, max: InboxAutoReplies::MAX_MESSAGE) if settings['away_message'].length > InboxAutoReplies::MAX_MESSAGE
    validate_greeting_resend_days(settings['greeting_resend_days'])
    validate_periods(settings['periods'])
  end

  def validate_greeting_resend_days(days)
    return if days.nil? || days.between?(1, InboxAutoReplies::MAX_GREETING_RESEND_DAYS)

    add_auto_reply_error(:greeting_resend_days_invalid, max: InboxAutoReplies::MAX_GREETING_RESEND_DAYS)
  end

  def validate_periods(periods)
    return add_auto_reply_error(:periods_too_many, max: InboxAutoReplies::MAX_PERIODS) if periods.size > InboxAutoReplies::MAX_PERIODS

    periods.each do |period|
      from = parse_local_time(period['starts_at'])
      to = parse_local_time(period['ends_at'])
      next add_auto_reply_error(:period_invalid) if from.nil? || to.nil?
      next add_auto_reply_error(:period_end_before_start) unless to > from

      add_auto_reply_error(:away_message_long, max: InboxAutoReplies::MAX_MESSAGE) if period['message'].length > InboxAutoReplies::MAX_MESSAGE
    end
  end

  def add_auto_reply_error(key, **values)
    message = I18n.t("inbox.auto_replies.errors.#{key}", **values)
    errors.add(:base, message) unless errors[:base].include?(message)
  end
end
