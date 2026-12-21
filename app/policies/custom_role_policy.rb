# Only administrators create roles and choose them for the team, so nobody can widen their own access.
class CustomRolePolicy < ApplicationPolicy
  def index?
    account_user&.administrator?
  end

  def create?
    index?
  end

  def update?
    index?
  end

  def destroy?
    index?
  end
end
