# Funnel campaigns send messages or start follow-ups for many customers at
# once: administrators and the roles with campaign_manage, for every action
# (the others get a 401). A role reaches only the funnels it sees (the controller).
class CrmCampaignPolicy < ApplicationPolicy
  def index?
    manager?
  end

  def show?
    manager?
  end

  def create?
    manager?
  end

  def update?
    manager?
  end

  def destroy?
    manager?
  end

  def preview?
    manager?
  end

  def start?
    manager?
  end

  def cancel?
    manager?
  end

  private

  def manager?
    account_user&.allowed?('campaign_manage') || false
  end
end
