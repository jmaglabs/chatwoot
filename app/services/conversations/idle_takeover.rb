# A person took a colleague's conversation after the customer waited longer
# than the account allows (assignee_idle_minutes, Conversations::ReplyRule).
# Writes in the conversation who took it, from whom and why, and tells the
# colleague: in the bell of the Caixa de Entrada, and by e-mail and push as
# they chose in Perfil > Notificações. Nothing goes to the customer.
class Conversations::IdleTakeover
  def initialize(conversation:, user:, previous:, waiting_since:)
    @conversation = conversation
    @user = user
    @previous = previous
    @waiting_since = waiting_since
  end

  def record
    return if @previous.blank? || @previous.id == @user.id

    @conversation.messages.create!(account_id: @conversation.account_id, inbox_id: @conversation.inbox_id,
                                   message_type: :activity, content: note)
    NotificationBuilder.new(notification_type: 'conversation_taken_over', user: @previous, account: @conversation.account,
                            primary_actor: @conversation, secondary_actor: @user).perform
  end

  private

  def note
    with_account_locale do
      I18n.t('conversations.activity.assignee.idle_takeover', user_name: @user.name, previous_name: @previous.name,
                                                              minutes: waited_minutes)
    end
  end

  def waited_minutes
    return 0 if @waiting_since.blank?

    ((Time.current - @waiting_since) / 60).floor
  end

  def with_account_locale(&)
    locale = @conversation.account.locale.presence
    locale = I18n.default_locale unless locale && I18n.available_locales.map(&:to_s).include?(locale.to_s)
    I18n.with_locale(locale, &)
  end
end
