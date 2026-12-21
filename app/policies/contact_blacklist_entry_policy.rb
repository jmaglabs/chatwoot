# Blacklist of the account (ContactBlacklist). Every member can see it and put a
# contact in it, to honor a request right away; only administrators take someone
# out, so that nobody frees a person by mistake.
class ContactBlacklistEntryPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def show?
    account_user.present?
  end

  def create?
    account_user.present?
  end

  def destroy?
    account_user.present? && account_user.administrator?
  end
end
