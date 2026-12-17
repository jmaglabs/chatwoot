# Feed de Atividades: what everyone did in the CRM. Administrators only, since
# it spans every funnel and inbox of the account.
class CrmActivityPolicy < ApplicationPolicy
  def index?
    account_user.present? && account_user.administrator?
  end
end
