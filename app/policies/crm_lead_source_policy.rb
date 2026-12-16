# Lead sources are account settings: only administrators see and change them
# (their public address lets anyone post leads into the funnel).
class CrmLeadSourcePolicy < ApplicationPolicy
  def index?
    administrator?
  end

  def show?
    administrator?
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

  def send_test?
    administrator?
  end

  def regenerate_token?
    administrator?
  end

  def events?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
