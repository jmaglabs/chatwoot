# Sets who also answers a conversation next to its assignee ("Também
# atendem") without asking them, where no invitation is needed ("Só o
# atribuído responde" off, or an integration of an administrator): adds and
# removes people, writes in the conversation who added or removed whom, tells
# the people added (like an assignment) and refreshes the conversation on every
# screen. The assignee is never one of them. See Conversations::Invitations.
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

    activity = Conversations::ActivityNote.new(@conversation)
    names, someone = activity.in_account_locale do
      [@conversation.account.users.where(id: user_ids).order(:name).map(&:name).to_sentence, I18n.t('conversations.activity.co_assignees.someone')]
    end
    activity.write("co_assignees.#{kind}", user_name: actor&.name || someone, names: names)
  end

  def notify(user_ids)
    @conversation.account.users.where(id: user_ids).where.not(id: actor&.id).find_each do |person|
      NotificationBuilder.new(notification_type: 'conversation_assignment', user: person, account: @conversation.account,
                              primary_actor: @conversation, secondary_actor: actor).perform
    end
  end
end
