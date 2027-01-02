class UserPolicy < ApplicationPolicy
  # The people of the account: everyone in the Chat lists them; in the other systems, who manages the teams.
  def index?
    chat_or_allowed?('team_manage')
  end

  def create?
    @account_user.administrator?
  end

  def update?
    @account_user.administrator?
  end

  def destroy?
    @account_user.administrator?
  end

  def bulk_create?
    @account_user.administrator?
  end
end
