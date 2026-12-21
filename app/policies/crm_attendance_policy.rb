# Atendimento page: everyone in the account sees the conversations of the
# inboxes they can open (filtered in Crm::Attendance). "Assumir" needs access
# to the inbox; "Transferir" is for the person who has the conversation and for
# administrators.
class CrmAttendancePolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def take?
    return false if account_user.blank?
    return true if account_user.administrator?

    record.inbox.members.exists?(id: user.id) && Conversations::RoleScope.new(account_user).allows?(record)
  end

  def transfer?
    return false if account_user.blank?

    account_user.administrator? || record.assignee_id == user.id
  end

  def targets?
    transfer?
  end
end
