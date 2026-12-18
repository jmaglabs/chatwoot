# CRM > Metas: every person of the account sees the goals screen (agents only
# their own row and the team total); only administrators change goals.
class CrmGoalPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def progress?
    account_user.present?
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

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
