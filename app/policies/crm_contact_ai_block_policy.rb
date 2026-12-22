# "AI blocked for this contact": every account member who talks to the customer
# can turn it on and off; each change goes to the audit log.
class CrmContactAiBlockPolicy < ApplicationPolicy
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
