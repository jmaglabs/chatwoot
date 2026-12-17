# Contact memory of the CRM AI: anyone of the account (the controller also
# checks that the person can see the contact).
class CrmContactMemoryPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def create?
    account_user.present?
  end

  def update?
    account_user.present?
  end

  def destroy?
    account_user.present?
  end
end
