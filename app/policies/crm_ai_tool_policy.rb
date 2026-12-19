# Tools of other systems for the AI agents (Agente de IA > Ferramentas): administrators only.
class CrmAiToolPolicy < ApplicationPolicy
  def index?
    administrator?
  end

  def show?
    administrator?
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
end
