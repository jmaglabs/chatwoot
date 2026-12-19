# Tools of other systems the AI agents may call (CrmAiTool): Agente de IA > Ferramentas.
# Administrators only. The secret (token or key) is written, never read back: the
# answers only say whether there is one and its last characters. In update, a blank
# secret keeps the saved one.
#
# POST test makes one real call with what is on the form (Crm::AiTools::Tester),
# without saving it and without AI. With id, it uses the saved secret of that tool.
# POST discover lists the tools of a server MCP on the form, the same way; it needs
# only the address and the access (no name nor description), and has its own limit.
#
# mcp_tools (kind "mcp") are the tools of the server the administrator chose, with
# the description and the parameters (a JSON schema) the server gave in discover.
class Api::V1::Accounts::Crm::AiToolsController < Api::V1::Accounts::Crm::BaseController
  PERMITTED = [:kind, :name, :description, :enabled, :http_method, :url, :auth_type, :auth_header_name, :secret, :body_template,
               { parameters: %i[name type required description] }].freeze
  MCP_TOOL_KEYS = %w[name description input_schema read_only].freeze

  requires_account_module :ai_agents
  rescue_from ActiveRecord::RecordInvalid, with: :render_tool_invalid

  before_action { authorize CrmAiTool }
  before_action :fetch_tool, only: %i[show update destroy]

  def index
    render json: { payload: tools.order(:name, :id).map { |tool| tool_json(tool) },
                   meta: { max_tools: CrmAiTool::MAX_PER_ACCOUNT, max_parameters: CrmAiTool::MAX_PARAMETERS,
                           max_mcp_tools: CrmAiTool::MAX_MCP_TOOLS,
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
  rescue Crm::AiTools::Tester::LimitReached => e
    render json: { message: CrmAiTool.error_text(e.key) }, status: :too_many_requests
  end

  def discover
    tool = tools.find(params[:id]) if params[:id].present?
    result = Crm::AiTools::Tester.new(account: Current.account, attributes: tool_params.merge(kind: 'mcp'), tool: tool).discover
    render json: { payload: result }
  rescue Crm::AiTools::Tester::LimitReached => e
    render json: { message: CrmAiTool.error_text(e.key) }, status: :too_many_requests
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
    attrs[:mcp_tools] = mcp_tools_param if params.key?(:mcp_tools)
    attrs
  end

  # The schema of each tool is free JSON: only its size and shape are checked (CrmAiTool).
  def mcp_tools_param
    Array(params.to_unsafe_h[:mcp_tools]).grep(Hash).map { |item| item.stringify_keys.slice(*MCP_TOOL_KEYS) }
  end

  def tool_json(tool)
    tool.slice(:id, :kind, :name, :description, :enabled, :http_method, :url, :auth_type, :auth_header_name, :parameters, :body_template,
               :mcp_tools, :secret_hint)
        .merge(has_secret: tool.secret_present?, ai_name: (tool.model_tool_name unless tool.mcp?), agents: agents_using(tool),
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
