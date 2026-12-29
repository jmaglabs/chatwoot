# Google Business Profile login and profiles of the account. Administrators only.
class GoogleBusinessConnectionPolicy < ApplicationPolicy
  def show?
    administrator?
  end

  def update?
    administrator?
  end

  def destroy?
    administrator?
  end

  def authorization?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
