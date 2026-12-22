# Members of the teams: everyone sees them; administrators and the roles with team_manage change them.
class TeamMemberPolicy < ApplicationPolicy
  def index?
    true
  end

  def create?
    @account_user.allowed?('team_manage')
  end

  def destroy?
    @account_user.allowed?('team_manage')
  end

  def update?
    @account_user.allowed?('team_manage')
  end
end
