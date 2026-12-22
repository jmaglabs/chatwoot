# Help center: everyone reads; administrators and the roles with knowledge_base_manage change it.
class ArticlePolicy < ApplicationPolicy
  def index?
    @account.users.include?(@user)
  end

  def update?
    @account_user.allowed?('knowledge_base_manage')
  end

  def show?
    @account_user.allowed?('knowledge_base_manage')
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

  def reorder?
    @account_user.allowed?('knowledge_base_manage')
  end

  def preview_token?
    show?
  end
end
