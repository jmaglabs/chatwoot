# CRM AI settings, provider keys and usage history: administrators only.
class CrmAiSettingPolicy < ApplicationPolicy
  def index?
    administrator?
  end

  def show?
    administrator?
  end

  def update?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
