# Tracked links of the Google ads: administrators only.
class CrmAdLinkPolicy < ApplicationPolicy
  def index?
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

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
