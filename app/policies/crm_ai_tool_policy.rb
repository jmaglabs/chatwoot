# Tools of other systems for the AI agents (Agente de IA > Ferramentas). The roles with
# ai_agent_manage see them and choose them for an agent; only administrators create,
# change, test or delete one, because a tool sends data to another system.
class CrmAiToolPolicy < ApplicationPolicy
  def index?
    manager?
  end

  def show?
    manager?
  end

  def create?
    administrator?
  end

  def update?
    administrator?
  end

  def destroy?
    administrator?
  end

  def test?
    administrator?
  end

  def discover?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end

  def manager?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
