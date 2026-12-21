# LGPD (anonymize a contact, automatic retention, requests of the data
# subject): administrators of the account only.
class LgpdPolicy < ApplicationPolicy
  def show?
    administrator?
  end

  def manage?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
