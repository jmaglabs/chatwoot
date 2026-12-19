# Tools of other systems the AI agents may call (CrmAiTool): Agente de IA > Ferramentas.
# Administrators only. The secret (token or key) is written, never read back: the
# answers only say whether there is one and its last characters. In update, a blank
# secret keeps the saved one.
#
# POST test makes one real call with what is on the form (Crm::AiTools::Tester),
# without saving it and without AI. With id, it uses the saved secret of that tool.
class Api::V1::Accounts::Crm::AiToolsController < Api::V1::Accounts::Crm::BaseController
  PERMITTED = [:name, :description, :enabled, :http_method, :url, :auth_type, :auth_header_name, :secret, :body_template,
               { parameters: %i[name type required description] }].freeze

  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_tool_invalid

  before_action { authorize CrmAiTool }
  before_action :fetch_tool, only: %i[show update destroy]

  def index
    render json: { payload: tools.order(:name, :id).map { |tool| tool_json(tool) },
                   meta: { max_tools: CrmAiTool::MAX_PER_ACCOUNT, max_parameters: CrmAiTool::MAX_PARAMETERS,
                           encryption_available: CrmAiSetting.encryption_available? } }
  end

  def show
    render json: { payload: tool_json(@tool) }
  end

  def create
    tool = CrmAiTool.create!(tool_params.merge(account: Current.account))
    render json: { payload: tool_json(tool) }, status: :created
  end

  def update
    @tool.update!(tool_params)
    render json: { payload: tool_json(@tool) }
  end

  def destroy
    @tool.destroy!
    head :no_content
  end

  def test
    tool = tools.find(params[:id]) if params[:id].present?
    arguments = params[:arguments].respond_to?(:permit) ? params[:arguments].permit!.to_h : {}
    result = Crm::AiTools::Tester.new(account: Current.account, attributes: tool_params, tool: tool, arguments: arguments).perform
    render json: { payload: result }
  rescue Crm::AiTools::Tester::LimitReached
    render json: { message: CrmAiTool.error_text(:test_limit) }, status: :too_many_requests
  end

  private

  def tools
    CrmAiTool.where(account_id: Current.account.id)
  end

  def fetch_tool
    @tool = tools.find(params[:id])
  end

  def tool_params
    attrs = params.permit(*PERMITTED).to_h
    attrs.delete(:secret) if attrs[:secret].blank?
    attrs[:parameters] ||= [] if params.key?(:parameters)
    attrs
  end

  def tool_json(tool)
    tool.slice(:id, :name, :description, :enabled, :http_method, :url, :auth_type, :auth_header_name, :parameters, :body_template,
               :secret_hint)
        .merge(has_secret: tool.secret_present?, ai_name: tool.model_tool_name, agents: agents_using(tool),
               updated_at: tool.updated_at&.iso8601)
  end

  # Agents whose published configuration uses the tool.
  def agents_using(tool)
    @agents ||= CrmAiAgent.where(account_id: Current.account.id).order(:name).select(:id, :name, :tool_choices).to_a
    @agents.filter_map do |agent|
      choice = Array(agent.tool_choices).find { |item| item['tool_id'] == tool.id }
      { id: agent.id, name: agent.name, mode: choice['mode'] } if choice
    end
  end

  def render_tool_invalid(exception)
    errors = exception.record.errors
    render json: { message: errors.map(&:message).uniq.join(' '), attributes: errors.attribute_names }, status: :unprocessable_content
  end
end
