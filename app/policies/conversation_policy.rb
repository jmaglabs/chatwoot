class ConversationPolicy < ApplicationPolicy
  def index?
    true
  end

  def destroy?
    account_user.present? && account_user.allowed?('conversation_delete') && show?
  end

  def export?
    account_user.present? && account_user.allowed?('conversation_export') && show?
  end

  def show?
    administrator? || agent_bot? || agent_can_view_conversation?
  end

  private

  def agent_can_view_conversation?
    (inbox_access? || team_access?) && Conversations::RoleScope.new(account_user).allows?(record)
  end

  def administrator?
    account_user&.administrator?
  end

  def agent_bot?
    user.is_a?(AgentBot)
  end

  def inbox_access?
    user.inboxes.where(account_id: account&.id).exists?(id: record.inbox_id)
  end

  def team_access?
    return false if record.team_id.blank?

    user.teams.where(account_id: account&.id).exists?(id: record.team_id)
  end
end
