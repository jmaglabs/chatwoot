# Equipe de IA: everyone of the account sees which agents exist and may use
# the Central de IA (what they may ask is Crm::AiTeam::Catalog); only
# administrators switch agents on and off and set their autonomy and limits.
class CrmAiTeamAgentPolicy < ApplicationPolicy
  def index?
    account_user.present?
  end

  def update?
    account_user.present? && account_user.administrator?
  end
end
