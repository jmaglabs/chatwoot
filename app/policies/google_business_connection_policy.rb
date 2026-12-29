# Google Business Profile logins and profiles of the account. Administrators only.
class GoogleBusinessConnectionPolicy < ApplicationPolicy
  def manage?
    account_user.present? && account_user.administrator?
  end
end
