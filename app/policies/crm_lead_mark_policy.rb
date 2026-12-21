# Any member of the account can mark a contact as a lead, unmark it, or change its
# situation and temperature. Converting many at once is for administrators.
class CrmLeadMarkPolicy < ApplicationPolicy
  def show?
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

  def convert_won_cards?
    account_user.present? && account_user.administrator?
  end
end
