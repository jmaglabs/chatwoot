# Short text, in the account language, for Meta errors of calls and call permission requests (JMAG Labs fork).
# Unknown codes keep Meta's own text.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/calling/troubleshooting
module Whatsapp::VoiceCalls::MetaErrorText
  CODES = [613, 131_026, 131_030, 138_000, 138_001, 138_005, 138_006, 138_009, 138_012, 138_013, 138_014, 138_017, 138_037].freeze

  def self.known?(code)
    code.to_s == 'network' || CODES.include?(code.to_s.to_i)
  end

  def self.text(code, fallback, account)
    return fallback unless known?(code)

    locale = account&.locale.to_s.tr('-', '_')
    locale = I18n.default_locale unless I18n.available_locales.map(&:to_s).include?(locale)
    I18n.with_locale(locale) { I18n.t("whatsapp_voice_calls.meta_errors.code_#{code}") }
  end
end
