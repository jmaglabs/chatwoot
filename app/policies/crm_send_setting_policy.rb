# Account-wide "stop sending" settings (exit keywords and emergency pause).
# Administrators only.
class CrmSendSettingPolicy < ApplicationPolicy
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
