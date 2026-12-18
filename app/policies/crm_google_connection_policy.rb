# Google Ads login of the account. Administrators only.
class CrmGoogleConnectionPolicy < ApplicationPolicy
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
