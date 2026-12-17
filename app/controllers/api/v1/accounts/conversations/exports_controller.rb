# Exportar conversa (PDF) e Ver exportações. Quem vê a conversa (administrador,
# agente da caixa ou da equipe) pode exportar; robôs não. O acesso à conversa é
# conferido de novo a cada pedido (BaseController). Administradores veem e
# abrem todas as exportações da conversa; agentes, só as que eles pediram.
class Api::V1::Accounts::Conversations::ExportsController < Api::V1::Accounts::Conversations::BaseController
  requires_account_module :conversation_pdf_export
  HISTORY_LIMIT = 50

  before_action :require_staff!
  before_action :find_export, only: [:show, :download]

  def index
    @exports = visible_exports.includes(:user, file_attachment: :blob).order(created_at: :desc, id: :desc).limit(HISTORY_LIMIT)
  end

  def show; end

  def create
    @export = @conversation.exports.active.find_by(user: current_user, options: export_options) || create_export
    render :show
  end

  # Entrega o PDF por esta rota autenticada (o arquivo nunca ganha link
  # público). Vencido, responde 410 mesmo que a limpeza ainda não tenha rodado.
  def download
    return render json: { error: 'expired' }, status: :gone if @export.expired? || @export.past_expiry?
    return head :not_found unless @export.downloadable?

    pdf = @export.file.open(&:read)
    AuditLogs::Recorder.conversation_export(@export, current_user, request.remote_ip, action: 'export_download')
    response.headers['Cache-Control'] = 'no-store'
    send_data pdf, type: 'application/pdf', disposition: 'inline', filename: @export.filename
  end

  private

  def create_export
    export = @conversation.exports.create!(account: Current.account, user: current_user, options: export_options)
    AuditLogs::Recorder.conversation_export(export, current_user, request.remote_ip, action: 'export_pdf')
    ConversationExports::GenerateJob.perform_later(export.id)
    export
  end

  def export_options
    @export_options ||= {
      'include_private' => ActiveModel::Type::Boolean.new.cast(params[:include_private]) == true,
      'since' => iso_time(params[:since]),
      'until' => iso_time(params[:until]),
      'time_zone' => ActiveSupport::TimeZone[params[:time_zone].to_s]&.tzinfo&.name || 'UTC',
      'locale' => I18n.locale.to_s
    }
  end

  def iso_time(value)
    return if value.blank?

    Time.iso8601(value.to_s).utc.iso8601
  rescue ArgumentError
    raise ActionController::BadRequest, 'since/until must be ISO 8601'
  end

  def find_export
    @export = visible_exports.find(params[:id])
  end

  def visible_exports
    return @conversation.exports if Current.account_user.administrator?

    @conversation.exports.where(user: current_user)
  end

  def require_staff!
    return if current_user.is_a?(User) && Current.account_user.present?

    raise Pundit::NotAuthorizedError
  end
end
