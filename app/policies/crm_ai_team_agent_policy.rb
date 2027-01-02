# Equipe de IA: everyone of the account may use the Central de IA and see what
# they asked (what they may ask is Crm::AiTeam::Catalog); administrators
# and the roles with ai_agent_manage switch agents on and off and set their
# autonomy and limits.
class CrmAiTeamAgentPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  # Which agents exist and how they are set: everyone in the Chat, where the Central de IA lists them;
  # in the other systems, who manages the AI.
  def team?
    account_user.present? && chat_or_allowed?('ai_agent_manage')
  end

  def update?
    account_user&.allowed?('ai_agent_manage') || false
  end
end
