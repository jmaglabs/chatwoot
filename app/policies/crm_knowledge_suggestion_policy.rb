# Self-learning queue of the CRM AI: administrators only, like the knowledge base.
class CrmKnowledgeSuggestionPolicy < ApplicationPolicy
  def index?
    administrator?
  end

  def approve?
    administrator?
  end

  def reject?
    administrator?
  end

  private

  def administrator?
    account_user.present? && account_user.administrator?
  end
end
