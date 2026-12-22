# AI agents (also routers and chatbots): administrators and the roles with ai_agent_manage.
class CrmAiAgentPolicy < ApplicationPolicy
  def index?
    manager?
  end

  def show?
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

  private

  def manager?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
