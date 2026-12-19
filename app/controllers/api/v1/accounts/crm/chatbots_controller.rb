# Chatbots of the account. Administrators only. The flow is edited as a draft
# (PUT draft) and reaches customers when it is published.
class Api::V1::Accounts::Crm::ChatbotsController < Api::V1::Accounts::Crm::BaseController
  include CrmChatbotErrors

  requires_account_module :chatbots

  before_action :check_access
  before_action :fetch_chatbot, except: [:index, :create]

  def index
    @chatbots = account_chatbots.includes(:inboxes, published_version: :user).order(:name, :id).to_a
    @active_runs = CrmChatbotRun.active.where(chatbot_id: @chatbots.map(&:id)).group(:chatbot_id).count
  end

  def show; end

  def create
    CrmChatbot.transaction do
      @chatbot = account_chatbots.create!(chatbot_params)
      versions.save_draft!(flow_param) if params.key?(:flow)
    end
    render :show, status: :created
  end

  def update
    @chatbot.update!(chatbot_params)
    render :show
  end

  def destroy
    @chatbot.destroy!
    head :ok
  end

  # A copy with the flow that is on the editor, not published and in no inbox.
  def duplicate
    source = @chatbot
    @chatbot = account_chatbots.create!(name: copy_name(source.name), description: source.description,
                                        draft: source.current_flow, draft_saved_at: Time.current, draft_saved_by: Current.user)
    source.files.blobs.each { |blob| @chatbot.files.attach(blob) }
    render :show, status: :created
  end

  def save_draft
    versions.save_draft!(flow_param)
    render :show
  end

  def discard_draft
    versions.discard_draft!
    render :show
  end

  def publish
    versions.publish!
    render :show
  end

  # A file for a message block. Returns what the block keeps.
  def media
    blob = Crm::Chatbots::Media.attach!(@chatbot, params[:file])
    render json: Crm::Chatbots::Media.to_block(blob)
  rescue Crm::Chatbots::Media::Invalid => e
    render json: { message: e.message }, status: :unprocessable_entity
  end

  # Runs the flow on the editor (saved or not) without sending anything. The
  # blocks must be complete; how it starts does not matter here.
  def test
    flow = params.key?(:flow) ? flow_param : @chatbot.current_flow
    problems = Crm::Chatbots::Validator.new(flow, account: Current.account, chatbot: @chatbot).test_errors
    return render_problems(problems) if problems.any?

    tester = Crm::Chatbots::Tester.new(@chatbot, flow: flow, state: params.to_unsafe_h[:state].as_json)
    render json: tester.call(params[:event].to_s, text: params[:text].to_s.presence)
  rescue Crm::Chatbots::Tester::Invalid
    render json: { message: I18n.t('crm_chatbots.test.invalid') }, status: :unprocessable_entity
  end

  private

  def check_access
    authorize CrmChatbot, :update?
  end

  def account_chatbots
    CrmChatbot.where(account_id: Current.account.id)
  end

  def fetch_chatbot
    @chatbot = account_chatbots.find(params[:id])
  end

  def versions
    Crm::Chatbots::Versions.new(@chatbot, user: Current.user)
  end

  def chatbot_params
    params.permit(:name, :description, :enabled)
  end

  # As plain JSON (string keys, no Rails wrappers).
  def flow_param
    params.to_unsafe_h[:flow].as_json
  end

  def render_problems(problems)
    render json: { message: problems.first[:message], problems: problems }, status: :unprocessable_entity
  end

  def copy_name(name)
    1.step do |number|
      suffix = I18n.t('crm_chatbots.copy_suffix', number: number > 1 ? " #{number}" : '')
      candidate = "#{name.first(CrmChatbot::NAME_MAX - suffix.length - 1)} #{suffix}"
      return candidate unless account_chatbots.exists?(['lower(name) = ?', candidate.downcase])
    end
  end
end
