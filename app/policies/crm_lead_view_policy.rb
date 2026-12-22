# Saved views of the leads page: whoever sees contacts saves and uses views;
# a view is changed or removed by the person who saved it or an administrator.
class CrmLeadViewPolicy < ApplicationPolicy
  def index?
    account_user&.allowed?('contact_view') || false
  end

  def create?
    index?
  end

  def update?
    index? && (record.user_id == user&.id || account_user.administrator?)
  end

  def destroy?
    update?
  end
end
