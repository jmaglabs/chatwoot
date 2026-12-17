# Tells the account administrators (e-mail) that the Conversions API needs
# attention, and keeps the alert on the connection so the Meta page shows it:
# - token_invalid: Meta refused the token (sending stops until a new one);
# - send_failed: Meta refused an event for good (e.g. dataset not linked);
# - silence: the account had events in the last 7 days and none reached Meta.
# The same alert goes out at most once a day. A sent event (or a good token,
# for token_invalid) clears it.
module MetaCapi::Alert
  KINDS = %w[token_invalid send_failed silence].freeze
  REPEAT_AFTER = 24.hours

  module_function

  def notify(connection, kind, message = nil)
    return unless connection&.persisted? && KINDS.include?(kind.to_s)
    return if repeated?(connection, kind.to_s)

    connection.update_columns(alert_kind: kind.to_s, alert_message: message.to_s.truncate(255).presence, # rubocop:disable Rails/SkipsModelValidations
                              alerted_at: Time.current)
    AdministratorNotifications::MetaCapiMailer.with(account: connection.account).alert(kind.to_s, message.to_s).deliver_later
  rescue StandardError => e
    Rails.logger.warn("[MetaCapi] alert #{kind} for account #{connection&.account_id} not sent (#{e.class.name})")
  end

  def resolve(connection, kinds = KINDS)
    return unless connection&.persisted? && kinds.include?(connection.alert_kind)

    connection.update_columns(alert_kind: nil, alert_message: nil, alerted_at: nil) # rubocop:disable Rails/SkipsModelValidations
  end

  # Texts saved for the account (alert, error of a row) follow the account language, like its e-mails.
  def in_account_locale(account, &)
    locale = account&.locale.to_s
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale)
    I18n.with_locale(locale, &)
  end

  def repeated?(connection, kind)
    connection.alert_kind == kind && connection.alerted_at.present? && connection.alerted_at > REPEAT_AFTER.ago
  end
end
