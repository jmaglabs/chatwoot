# Configurações > Auditoria: lista o que foi alterado na conta, por quem e de onde.
# Só administradores. Filtros: q (texto), types[] (tipo do registro, ou Other para os tipos sem
# filtro próprio), since/until (timestamps unix), sort (asc/desc) e page.
class Api::V1::Accounts::AuditLogsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25
  SORT_ORDERS = %w[asc desc].freeze

  before_action :check_admin_authorization?

  def index
    @current_page = [params[:page].to_i, 1].max
    audits = AuditLogs::Search.new(Current.account, **filters).audits
    @total_entries = audits.count
    @audit_logs = audits.includes(:auditable, :user)
                        .reorder(created_at: sort_order, id: sort_order)
                        .page(@current_page).per(PER_PAGE)
    @per_page = PER_PAGE
  end

  private

  def filters
    { query: params[:q], types: params[:types], since: params[:since], until_time: params[:until] }
  end

  def sort_order
    SORT_ORDERS.include?(params[:sort]) ? params[:sort].to_sym : :desc
  end
end
