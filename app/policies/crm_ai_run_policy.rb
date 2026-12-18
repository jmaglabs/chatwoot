# What the AI agents did in every conversation of the account: administrators only.
class CrmAiRunPolicy < ApplicationPolicy
  def index?
    account_user.present? && account_user.administrator?
  end

  def show?
    index?
  end
end
