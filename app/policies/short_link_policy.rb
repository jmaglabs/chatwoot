# Short links: whoever has that system in the account (AccountSystemGuard) manages every link of
# it. Only people of the account: a bot or an integration has no system.
class ShortLinkPolicy < ApplicationPolicy
  def index?
    person?
  end

  def show?
    person?
  end

  def create?
    person?
  end

  def update?
    person?
  end

  def destroy?
    person?
  end

  def report?
    person?
  end

  def campaigns?
    person?
  end

  private

  def person?
    account_user.present? && account_user.system?(AccountSystems::LINKS)
  end
end
