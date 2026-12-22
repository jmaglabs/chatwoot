# Inbox campaigns: administrators and the roles with campaign_manage.
class CampaignPolicy < ApplicationPolicy
  def index?
    @account_user.allowed?('campaign_manage')
  end

  def update?
    @account_user.allowed?('campaign_manage')
  end

  def show?
    @account_user.allowed?('campaign_manage')
  end

  def create?
    @account_user.allowed?('campaign_manage')
  end

  def destroy?
    @account_user.allowed?('campaign_manage')
  end
end
