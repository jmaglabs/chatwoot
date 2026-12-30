module InboxAgentAvailability
  extend ActiveSupport::Concern

  # The members whose role opens its conversations: an email inbox needs the Webmail.
  def serving_members
    return members unless email?

    members.where(id: account.account_users.allowed('webmail_view').select(:user_id))
  end

  def assignable_agent?(user_id)
    assignable_agents.any? { |agent| agent.id == user_id.to_i }
  end

  def assignable_agents
    (account.users.where(id: serving_members.select(:id)) + account.administrators).uniq
  end

  def available_agents
    online_members.where(account_users: { accepts_conversations: true })
  end

  def member_ids_with_assignment_capacity
    member_ids
  end

  private

  def online_members
    online_agent_ids = fetch_online_agent_ids
    return inbox_members.none if online_agent_ids.empty?

    inbox_members
      .where(user_id: serving_members.select(:id))
      .joins(user: :account_users)
      .where(users: { id: online_agent_ids }, account_users: { account_id: account_id })
      .includes(:user)
  end

  def fetch_online_agent_ids
    OnlineStatusTracker.get_available_users(account_id)
                       .select { |_key, value| value.eql?('online') }
                       .keys
                       .map(&:to_i)
  end
end
