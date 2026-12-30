# Writes a line of the history of a conversation ("X convidou Y…"), in the language of the account.
class Conversations::ActivityNote
  def initialize(conversation)
    @conversation = conversation
  end

  # key: under conversations.activity.
  def write(key, **values)
    content = in_account_locale { I18n.t("conversations.activity.#{key}", **values) }
    @conversation.messages.create!(account_id: @conversation.account_id, inbox_id: @conversation.inbox_id,
                                   message_type: :activity, content: content)
  end

  def in_account_locale(&)
    locale = @conversation.account.locale.presence
    locale = I18n.default_locale unless locale && I18n.available_locales.map(&:to_s).include?(locale.to_s)
    I18n.with_locale(locale, &)
  end
end
