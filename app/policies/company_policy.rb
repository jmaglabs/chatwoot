# Companies group the contacts, so they follow the contact permissions.
class CompanyPolicy < ApplicationPolicy
  def index?
    allowed?('contact_view')
  end

  def search?
    index?
  end

  def show?
    index?
  end

  def create?
    index? && allowed?('contact_edit')
  end

  def update?
    create?
  end

  def avatar?
    update?
  end

  def destroy_custom_attributes?
    update?
  end

  def destroy?
    allowed?('contact_delete')
  end

  private

  def allowed?(permission)
    account_user.present? && account_user.allowed?(permission)
  end
end
