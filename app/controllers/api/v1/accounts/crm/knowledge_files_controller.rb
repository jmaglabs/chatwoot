# Files of the account knowledge base, next to the articles
# (KnowledgeItemsController). The text is read in the background: the screen
# asks for the list while a file is "reading". Administrators only.
class Api::V1::Accounts::Crm::KnowledgeFilesController < Api::V1::Accounts::Crm::BaseController
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_file_invalid
  before_action :fetch_file, only: %i[show update destroy download]

  def index
    authorize CrmKnowledgeFile, :index?
    render json: {
      payload: file_scope.recent_first.map { |file| file_json(file) },
      meta: { kinds: CrmKnowledgeFile::KINDS, max_file_size: CrmKnowledgeFile::MAX_SIZE }
    }
  end

  # The text the AI can use.
  def show
    authorize @file
    render json: { payload: file_json(@file).merge(text: @file.text) }
  end

  def create
    authorize CrmKnowledgeFile, :create?
    upload = Crm::Knowledge::Upload.new(params[:file])
    return render_error(upload_error_text(upload.error)) if upload.error

    file = upload.save(Current.account, Current.user, subject: params[:subject])
    return render_error(file.errors.map(&:message).uniq.join(' ')) unless file.persisted?

    render json: { payload: file_json(file) }, status: :created
  end

  def update
    authorize @file
    @file.update!(params.permit(:active, :subject))
    render json: { payload: file_json(@file) }
  end

  def destroy
    authorize @file
    @file.destroy!
    head :no_content
  end

  # Always as an attachment, so the browser never opens an untrusted file here.
  def download
    authorize @file
    response.headers['X-Content-Type-Options'] = 'nosniff'
    response.headers['Cache-Control'] = 'no-store'
    send_data @file.file.open(&:read), filename: @file.name, type: 'application/octet-stream', disposition: 'attachment'
  end

  private

  def file_scope
    Current.account.crm_knowledge_files
  end

  def fetch_file
    @file = file_scope.find(params[:id])
  end

  def file_json(file)
    file.slice(:id, :name, :kind, :byte_size, :status, :failure, :active, :subject, :pages, :image_pages).merge(created_at: file.created_at.to_i)
  end

  def upload_error_text(key)
    I18n.t("crm_knowledge.errors.#{key}", max: CrmKnowledgeFile::MAX_SIZE / 1.megabyte)
  end

  def render_file_invalid(exception)
    render_error(exception.record.errors.map(&:message).uniq.join(' '))
  end

  def render_error(message)
    render json: { message: message }, status: :unprocessable_content
  end
end
