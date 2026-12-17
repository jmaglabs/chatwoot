# Evolução da IA: failures and results of every AI agent of the account.
# Administrators only, since it spans every inbox and conversation.
class CrmAiEvolutionPolicy < ApplicationPolicy
  def show?
    account_user.present? && account_user.administrator?
  end
end
