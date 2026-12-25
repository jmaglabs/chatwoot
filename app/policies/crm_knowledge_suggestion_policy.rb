# Self-learning queue of the CRM AI: administrators and the roles with ai_agent_manage, like the knowledge base.
class CrmKnowledgeSuggestionPolicy < ApplicationPolicy
  def index?
    manager?
  end

  def approve?
    manager?
  end

  def reject?
    manager?
  end

  def bulk_review?
    manager?
  end

  private

  def manager?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
