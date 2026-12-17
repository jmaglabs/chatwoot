# Seller who owns a contact: everyone of the account sees it (the controller
# also checks that the person can see the contact); only admins change it.
class CrmContactOwnerPolicy < ApplicationPolicy
  def show?
    account_user.present?
  end

  def update?
    account_user&.administrator? || false
  end

  def destroy?
    update?
  end
end
