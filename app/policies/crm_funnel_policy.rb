# Admins see and manage every funnel of the account. Agents only see the
# funnels they are members of, can work with their cards, and cannot change
# funnel settings.
class CrmFunnelPolicy < ApplicationPolicy
  class Scope < ApplicationPolicy::Scope
    def resolve
      return scope.none if account_user.blank?
      return scope if account_user.administrator?

      scope.where(id: CrmFunnelMember.where(user_id: user.id).select(:funnel_id))
    end
  end

  def index?
    account_user.present?
  end

  def show?
    administrator? || record.member?(user)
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
