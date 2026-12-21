# Admins see and manage every funnel of the account. The others, when their role
# opens the CRM, see the funnels they are members of (or every one, with
# crm_all_funnels) and work with their cards (CrmTaskPolicy); they cannot change
# funnel settings.
class CrmFunnelPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.none unless account_user&.allowed?('crm_view')
      return scope if account_user.allowed?('crm_all_funnels')

      scope.where(id: CrmFunnelMember.where(user_id: user.id).select(:funnel_id))
    end
  end

  def index?
    account_user.present?
  end

  def show?
    return false unless account_user&.allowed?('crm_view')

    account_user.allowed?('crm_all_funnels') || record.member?(user)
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

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
