# Any member of the account can mark a contact as a lead, or unmark it.
class CrmLeadMarkPolicy < ApplicationPolicy
  def show?
    account_user.present?
  end

  def create?
    account_user.present?
  end

  def destroy?
    account_user.present?
  end
end
