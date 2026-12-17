# Meta Conversions API settings of the account. Administrators only.
class CrmMetaConnectionPolicy < ApplicationPolicy
  def show?
    administrator?
  end

  def update?
    administrator?
  end

  def check_token?
    administrator?
  end

  def test_event?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
