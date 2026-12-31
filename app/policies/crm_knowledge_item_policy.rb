# Knowledge base of the CRM AI: administrators and the roles with ai_agent_manage.
class CrmKnowledgeItemPolicy < ApplicationPolicy
  def index?
    manager?
  end

  def create?
    manager?
  end

  def update?
    manager?
  end

  def destroy?
    manager?
  end

  def organize?
    manager?
  end

  private

  def manager?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
