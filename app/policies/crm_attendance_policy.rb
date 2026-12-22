# Atendimento page: who has it in their role sees the conversations of the
# inboxes they can open (filtered in Crm::Attendance). "Assumir" needs access
# to the inbox; "Transferir" is for the person who has the conversation and for
# administrators.
class CrmAttendancePolicy < ApplicationPolicy
  def index?
    account_user&.allowed?('attendance_view') || false
  end

  def take?
    return false unless index?
    return true if account_user.administrator?

    record.inbox.members.exists?(id: user.id) && Conversations::RoleScope.new(account_user).allows?(record)
  end

  def transfer?
    return false unless index? && account_user.allowed?('conversation_assign')

    account_user.administrator? || record.assignee_id == user.id
  end

  def targets?
    transfer?
  end
end
