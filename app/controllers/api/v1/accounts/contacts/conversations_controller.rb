class Api::V1::Accounts::Contacts::ConversationsController < Api::V1::Accounts::Contacts::BaseController
  RESULTS_PER_PAGE = 25

  # Scoped to a conversation, this returns it with the ones numbered around it: the in-thread
  # navigation walks the whole history by number and never needs more than that. The creation
  # date does not decide: an imported conversation keeps its old date under a new number.
  def index
    conversations = if params[:conversation_id].present?
                      conversation_with_neighbours(params[:conversation_id])
                    else
                      permitted_conversations.order(last_activity_at: :desc, id: :desc).limit(RESULTS_PER_PAGE)
                    end
    @conversations = Conversations::MessageSummaryLoader.new(conversations).perform
  end

  private

  def permitted_conversations
    conversations = Current.account.conversations.includes(
      :assignee, :contact, :taggings, :contact_inbox
    ).preload(
      :conversation_participants,
      inbox: :channel,
      ai_assignee: { avatar_attachment: [:blob] }
    ).where(contact_id: @contact.id)

    Conversations::PermissionFilterService.new(
      conversations,
      Current.user,
      Current.account
    ).perform
  end

  def conversation_with_neighbours(display_id)
    conversation = permitted_conversations.find_by!(display_id: display_id)
    number = conversation.display_id
    previous_one = permitted_conversations.where(display_id: ...number).order(display_id: :desc).first
    next_one = permitted_conversations.where(display_id: (number + 1)..).order(display_id: :asc).first

    [previous_one, conversation, next_one].compact
  end
end
