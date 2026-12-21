# Why Meta refused a reaction, in simple words. The codes mean something else for a common message.
# https://developers.facebook.com/documentation/business-messaging/whatsapp/messages/reaction-messages
module Whatsapp::ReactionErrorText
  KEYS = { 131_009 => :message_unavailable, 131_047 => :window_closed }.freeze

  def self.text(channel, error, locale: I18n.locale)
    locale = locale.presence || I18n.default_locale
    key = KEYS[error.code]
    return error.user_message(channel, locale: locale) unless key

    I18n.t("message_reactions.errors.#{key}", locale: locale)
  end
end
