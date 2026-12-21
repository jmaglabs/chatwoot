# Handoffs: administrators see all; agents see, attend and release the ones of
# inboxes they belong to (filtered in the controller).
class CrmAiHandoffPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def resolve?
    return false if account_user.blank?
    return true if account_user.administrator?

    record.conversation.inbox.members.exists?(id: user.id) && Conversations::RoleScope.new(account_user).allows?(record.conversation)
  end

  def acknowledge?
    resolve?
  end
end
