# Members of the teams: everyone in the Chat sees them; administrators and the roles with team_manage change
# them, and see them from the other systems too.
class TeamMemberPolicy < ApplicationPolicy
  def index?
    chat_or_allowed?('team_manage')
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
