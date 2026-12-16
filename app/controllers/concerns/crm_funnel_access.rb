# Shared by the CRM funnel endpoints and the conversation "Funis" endpoints.
module CrmFunnelAccess
  extend ActiveSupport::Concern

  included do
    before_action :ensure_crm_account_user!
    rescue_from ActiveRecord::RecordInvalid, with: :render_crm_record_invalid
  end

  private

  # Only people of the account (admins and agents) use funnels, not bots.
  def ensure_crm_account_user!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end

  # Funnels the current user can see. Anything outside this scope is a 404.
  def visible_funnels
    CrmFunnelPolicy::Scope.new(pundit_user, CrmFunnel.where(account_id: Current.account.id)).resolve
  end

  def render_crm_record_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_entity
  end

  def render_crm_error(key)
    render json: { message: I18n.t("crm_funnels.errors.#{key}") }, status: :unprocessable_entity
  end
end
