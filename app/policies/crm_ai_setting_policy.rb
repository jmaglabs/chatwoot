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

  # What the AI agent form reads (providers ready, defaults, this month's usage; never
  # the keys): also for the roles with ai_agent_manage. Changing stays with administrators.
  def summary?
    administrator? || account_user&.allowed?('ai_agent_manage') || false
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
