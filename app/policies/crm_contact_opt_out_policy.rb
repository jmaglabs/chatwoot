# "Do not send automated messages" mark of a contact. Every member of the
# account can see it and mark it (to honor a customer's request right away);
# only administrators can remove it, so a customer's "stop" is not undone by
# mistake.
class CrmContactOptOutPolicy < ApplicationPolicy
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
