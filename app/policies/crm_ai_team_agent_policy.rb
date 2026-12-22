# Equipe de IA: everyone of the account sees which agents exist and may use
# the Central de IA (what they may ask is Crm::AiTeam::Catalog); administrators
# and the roles with ai_agent_manage switch agents on and off and set their
# autonomy and limits.
class CrmAiTeamAgentPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def update?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
