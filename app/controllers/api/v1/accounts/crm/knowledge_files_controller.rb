# Files of the account knowledge base, next to the articles
# (KnowledgeItemsController). The text is read and separated into topics in the
# background: the screen asks for the list meanwhile. Sending and separating
# need an AI ready. Administrators only.
class Api::V1::Accounts::Crm::KnowledgeFilesController < Api::V1::Accounts::Crm::BaseController
  # The Cérebro belongs to every system of the account: its own permission still decides who gets in.
  account_system :any
  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_file_invalid
  rescue_from Crm::Knowledge::TopicsConfirm::Refused, with: :render_refused
  before_action :fetch_file, only: %i[show update destroy download topics discard_topics confirm_topics]

  def index
    authorize CrmKnowledgeFile, :index?
    render json: {
      payload: file_scope.recent_first.map { |file| file_json(file) },
      meta: { kinds: CrmKnowledgeFile::KINDS, max_file_size: CrmKnowledgeFile::MAX_SIZE, ai_blocked: ai_blocked }
    }
  end

  # The text the AI can use, the topics waiting to be confirmed and what separating them costs.
  def show
    authorize @file
    draft = @file.topics_draft || {}
    render json: {
      payload: file_json(@file).merge(text: @file.text, topics_token: draft['token'], topics_list: Array(draft['topics']),
                                      estimate: Crm::Knowledge::Topics.estimate(@file))
    }
  end

  def create
    authorize CrmKnowledgeFile, :create?
    return render_error(ai_blocked_message) if ai_blocked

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

  # Separates the file into topics (or goes on after a failure), on the AI of the account.
  def topics
    authorize @file
    return render_error(ai_blocked_message) if ai_blocked
    return render_error(I18n.t('crm_knowledge.errors.topics_unavailable')) unless Crm::Knowledge::Topics.start(@file)

    render json: { payload: file_json(@file) }
  end

  # The file stays as it was.
  def discard_topics
    authorize @file
    Crm::Knowledge::Topics.discard(@file)
    render json: { payload: file_json(@file) }
  end

  # The topics as the person left them become articles and the file is erased.
  def confirm_topics
    authorize @file
    items = Crm::Knowledge::TopicsConfirm.new(
      @file, user: Current.user, token: params[:token], topics: params.permit(topics: %i[title content subject])[:topics]
    ).perform
    render json: { payload: { created: items.size } }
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
    file.slice(:id, :name, :kind, :byte_size, :status, :failure, :active, :subject, :pages, :image_pages)
        .merge(created_at: file.created_at.to_i, topics: Crm::Knowledge::Topics.summary(file.topics_draft))
  end

  def ai_blocked
    Crm::AiTeam.blocked_reason(Current.account)&.to_s
  end

  # An AI at its monthly limit is set up: what to change is another thing.
  def ai_blocked_message
    I18n.t(ai_blocked == 'over_budget' ? 'crm_knowledge.errors.ai_over_budget' : 'crm_knowledge.errors.ai_required')
  end

  def render_refused(exception)
    message = I18n.t("crm_knowledge.errors.#{exception.code}", **exception.options)
    render json: { message: message }, status: exception.code == :topics_changed ? :conflict : :unprocessable_content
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
