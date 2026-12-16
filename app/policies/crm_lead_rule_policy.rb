# Lead rules are account settings: only administrators see and change them.
class CrmLeadRulePolicy < ApplicationPolicy
  def index?
    administrator?
  end

  def show?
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

  def existing_contacts?
    administrator?
  end

  def mark_existing_contacts?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
