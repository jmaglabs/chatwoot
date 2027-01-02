# The team that follows a conversation live: the administrators and the members of its inbox,
# less the ones whose role does not open it (Conversations::RoleScope) and the ones without the
# Chat system (AccountSystems).
class Conversations::Audience
  REVOKED_EVENT = 'conversation.access_revoked'.freeze

  # include_ids: people who are in it anyway, such as the agents of a call.
  def initialize(conversation, include_ids: [])
    @conversation = conversation
    @include_ids = include_ids
  end

  def self.tokens(conversation)
    new(conversation).tokens
  end

  def members
    people = inbox_members.where.not(id: without_chat.select(:user_id))
    refused_ids.any? ? people.where.not(id: refused_ids) : people
  end

  def tokens
    (members.pluck(:pubsub_token) + @conversation.account.administrators.pluck(:pubsub_token)).compact.uniq
  end

  # The conversation went to someone else: it leaves the screen of who cannot open it anymore.
  # Only the number goes, never its content.
  def announce_revoked
    return if refused_ids.empty?

    ActionCableBroadcastJob.perform_later(inbox_members.where(id: refused_ids).pluck(:pubsub_token).compact, REVOKED_EVENT,
                                          { account_id: @conversation.account_id, id: @conversation.display_id })
  end

  private

  def inbox_members
    @conversation.inbox.members
  end

  def without_chat
    AccountUser.where(account_id: @conversation.account_id).without_system(AccountSystems::CHAT)
  end

  def refused_ids
    @refused_ids ||= AccountUser.agent.where(account_id: @conversation.account_id).joins(:custom_role).includes(:custom_role)
                                .reject { |account_user| Conversations::RoleScope.new(account_user).allows?(@conversation) }
                                .map(&:user_id) - @include_ids
  end
end
