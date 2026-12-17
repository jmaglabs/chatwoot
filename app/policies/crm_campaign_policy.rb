# Funnel campaigns send messages or start follow-ups for many customers at
# once: administrators only, for every action (agents get a 401).
class CrmCampaignPolicy < ApplicationPolicy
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

  def preview?
    administrator?
  end

  def start?
    administrator?
  end

  def cancel?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
