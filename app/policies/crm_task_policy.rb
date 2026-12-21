# Cards of the funnels. Which funnels the person sees comes first (CrmFunnelPolicy::Scope).
class CrmTaskPolicy < ApplicationPolicy
  def create?
    account_user.allowed?('crm_edit')
  end

  def update?
    create?
  end

  def move?
    create?
  end

  def destroy?
    account_user.allowed?('crm_delete')
  end
end
