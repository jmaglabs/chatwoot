# CRM AI settings and usage history: administrators only.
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

  def test_connection?
    administrator?
  end

  def remove_api_key?
    administrator?
  end

  def test_openrouter?
    administrator?
  end

  def remove_openrouter_api_key?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
