# account_alerts: a warning of Meta about the number or the business (e.g. the sending limit could not
# go up). Informational alerts, such as an approved official account, are not e-mailed.
class Whatsapp::AccountEvents::AccountAlert < Whatsapp::AccountEvents::BaseHandler
  def perform
    type = code(info[:alert_type])
    return if type.nil?

    notifier.record(subject: "alert:#{type}", kind: 'account_alert', state: "#{code(info[:alert_severity])}:#{code(info[:alert_status])}",
                    active: info[:alert_status] != 'NONE', email: info[:alert_severity] != 'INFORMATIONAL',
                    number_only: value[:entity_type] == 'PHONE_NUMBER', data: { alert: description(type) })
    sync_health
  end

  private

  def description(type)
    info[:alert_description].to_s.squish.truncate(300).presence || type.tr('_', ' ').downcase
  end

  def info
    value[:alert_info].is_a?(Hash) ? value[:alert_info] : {}
  end
end
