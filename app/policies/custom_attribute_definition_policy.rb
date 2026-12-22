# Custom attributes: everyone sees them; administrators and the roles with custom_attribute_manage change them.
class CustomAttributeDefinitionPolicy < ApplicationPolicy
  def index?
    @account_user.administrator? || @account_user.agent?
  end

  def show?
    @account_user.administrator? || @account_user.agent?
  end

  def create?
    @account_user.allowed?('custom_attribute_manage')
  end

  def update?
    @account_user.allowed?('custom_attribute_manage')
  end

  def destroy?
    @account_user.allowed?('custom_attribute_manage')
  end
end
