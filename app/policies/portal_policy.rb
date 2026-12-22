# Help center: everyone reads; administrators and the roles with knowledge_base_manage change it.
class PortalPolicy < ApplicationPolicy
  def index?
    @account.users.include?(@user)
  end

  def update?
    @account_user.allowed?('knowledge_base_manage')
  end

  def show?
    @account.users.include?(@user)
  end

  def edit?
    @account_user.allowed?('knowledge_base_manage')
  end

  def create?
    @account_user.allowed?('knowledge_base_manage')
  end

  def destroy?
    @account_user.allowed?('knowledge_base_manage')
  end

  def logo?
    @account_user.allowed?('knowledge_base_manage')
  end

  def remove_locale?
    @account_user.allowed?('knowledge_base_manage')
  end

  def send_instructions?
    @account_user.allowed?('knowledge_base_manage')
  end

  def ssl_status?
    @account.users.include?(@user)
  end
end
