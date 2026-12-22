# Sets who also answers a conversation next to its assignee ("Também
# atendem"): adds and removes people, writes in the conversation who added or
# removed whom, tells the people added (like an assignment) and refreshes the
# conversation on every screen. The assignee is never one of them.
class Conversations::CoAssigneesUpdate
  def initialize(conversation:, user:, user_ids:)
    @conversation = conversation
    @user = user
    @user_ids = Array(user_ids).map(&:to_i).uniq - [conversation.assignee_id]
  end

  def perform
    added = @user_ids - current_ids
    removed = current_ids - @user_ids
    ActiveRecord::Base.transaction do
      added.each { |user_id| @conversation.conversation_co_assignees.create!(user_id: user_id, created_by: actor) }
      @conversation.conversation_co_assignees.where(user_id: removed).delete_all if removed.any?
    end
    announce(added, removed)
    @conversation.co_assignees.reload
  end

  private

  def current_ids
    @current_ids ||= @conversation.conversation_co_assignees.pluck(:user_id)
  end

  def actor
    @user if @user.is_a?(User)
  end

  def announce(added, removed)
    return if added.empty? && removed.empty?

    note(:added, added)
    note(:removed, removed)
    notify(added)
    @conversation.reload.dispatch_conversation_updated_event
  end

  def note(kind, user_ids)
    return if user_ids.empty?

    names = @conversation.account.users.where(id: user_ids).order(:name).map(&:name).to_sentence
    content = with_account_locale do
      I18n.t("conversations.activity.co_assignees.#{kind}", user_name: actor&.name || I18n.t('conversations.activity.co_assignees.someone'),
                                                            names: names)
    end
    @conversation.messages.create!(account_id: @conversation.account_id, inbox_id: @conversation.inbox_id,
                                   message_type: :activity, content: content)
  end

  def notify(user_ids)
    @conversation.account.users.where(id: user_ids).where.not(id: actor&.id).find_each do |person|
      NotificationBuilder.new(notification_type: 'conversation_assignment', user: person, account: @conversation.account,
                              primary_actor: @conversation, secondary_actor: actor).perform
    end
  end

  def with_account_locale(&)
    locale = @conversation.account.locale.presence
    locale = I18n.default_locale unless locale && I18n.available_locales.map(&:to_s).include?(locale.to_s)
    I18n.with_locale(locale, &)
  end
end
