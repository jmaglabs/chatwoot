# Actions waiting for the team: administrators and the roles with ai_agent_manage.
class CrmAiActionApprovalPolicy < ApplicationPolicy
  def index?
    manager?
  end

  def approve?
    manager?
  end

  def reject?
    manager?
  end

  private

  def manager?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
