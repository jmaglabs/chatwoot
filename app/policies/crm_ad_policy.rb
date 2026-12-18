# The ads page shows how the account's money in ads turns into conversations
# and sales: administrators only, like the lead sources and rules.
class CrmAdPolicy < ApplicationPolicy
  def index?
    administrator?
  end

  def show?
    administrator?
  end

  # Spend and return: the money never leaves to anybody else.
  def report?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
