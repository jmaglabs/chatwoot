# Labels: everyone sees them; administrators and the roles with label_manage change them.
class LabelPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.agent?
  end

  def update?
    @account_user.allowed?('label_manage')
  end

  def show?
    @account_user.allowed?('label_manage')
  end

  def create?
    @account_user.allowed?('label_manage')
  end

  def destroy?
    @account_user.allowed?('label_manage')
  end
end
