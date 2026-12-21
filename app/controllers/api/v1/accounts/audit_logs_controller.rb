# Configurações > Auditoria: lista o que foi alterado na conta, por quem e de onde.
# Só administradores. Filtros: q (texto), types[] (tipo do registro, ou Other para os tipos sem
# filtro próprio), since/until (timestamps unix), sort (asc/desc) e page.
class Api::V1::Accounts::AuditLogsController < Api::V1::Accounts::BaseController
  PER_PAGE = 25
  SORT_ORDERS = %w[asc desc].freeze
  SUPPORTED_TYPES = %w[User AccountUser Team TeamMember InboxMember Account Inbox Webhook AutomationRule Macro Conversation Message Contact
                       AgentBot CrmAiAgentInbox CrmAiRouterInbox CrmAiSetting CrmAiProviderKey CrmAiMcpAccess CrmGoal
                       CrmChatbot CrmChatbotInbox CrmAiTool CustomRole].freeze
  # Entradas antigas do super admin ficaram com o nome da classe STI: contam como Entrar/sair.
  TYPE_ALIASES = { 'User' => %w[User SuperAdmin] }.freeze
  OTHER_TYPE = 'Other'.freeze

  before_action :check_admin_authorization?

  def index
    @current_page = [params[:page].to_i, 1].max
    audits = filtered_audits
    @total_entries = audits.count
    @audit_logs = audits.includes(:auditable, :user)
                        .reorder(created_at: sort_order, id: sort_order)
                        .page(@current_page).per(PER_PAGE)
    @per_page = PER_PAGE
  end

  private

  def filtered_audits
    audits = Audited::Audit.where(associated_type: 'Account', associated_id: Current.account.id)
    audits = filter_by_type(audits)
    audits = filter_by_period(audits)
    filter_by_text(audits)
  end

  def requested_types
    @requested_types ||= Array(params[:types]).map(&:to_s) & [*SUPPORTED_TYPES, OTHER_TYPE]
  end

  def filter_by_type(audits)
    return audits if requested_types.empty?

    types = requested_types.flat_map { |type| TYPE_ALIASES.fetch(type, [type]) } - [OTHER_TYPE]
    scope = audits.where(auditable_type: types)
    return scope unless requested_types.include?(OTHER_TYPE)

    known = SUPPORTED_TYPES.flat_map { |type| TYPE_ALIASES.fetch(type, [type]) }
    scope.or(audits.where.not(auditable_type: known))
  end

  def filter_by_period(audits)
    since = params[:since].to_i
    until_time = params[:until].to_i
    return audits unless since.positive? && until_time.positive?

    audits.where(created_at: Time.zone.at(since)..Time.zone.at(until_time))
  end

  def filter_by_text(audits)
    term = params[:q].to_s.strip
    return audits if term.length < 3

    like = "%#{ActiveRecord::Base.sanitize_sql_like(term)}%"
    audits.joins("LEFT JOIN users ON users.id = audits.user_id AND audits.user_type = 'User'")
          .where('users.name ILIKE :like OR users.email ILIKE :like OR audits.auditable_type ILIKE :like ' \
                 'OR audits.action ILIKE :like OR audits.audited_changes::text ILIKE :like', like: like)
  end

  def sort_order
    SORT_ORDERS.include?(params[:sort]) ? params[:sort].to_sym : :desc
  end
end
