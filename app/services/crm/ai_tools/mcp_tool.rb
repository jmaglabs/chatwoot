# One allowed tool of a server MCP (CrmAiTool of kind "mcp") as the model sees it: the
# description and the parameters saved when the administrator chose it (never what the
# server says later), plus what the server is for. Like Crm::AiTools::HttpTool, the
# toolbox decides what may run and what goes back to the model.
class Crm::AiTools::McpTool < RubyLLM::Tool
  MAX_DESCRIPTION = 1_500

  attr_reader :record, :mode, :tool_name

  def initialize(record:, entry:, model_name:, mode:, toolbox:)
    super()
    @record = record
    @tool_name = entry['name']
    @entry = entry
    @model_name = model_name
    @mode = mode
    @toolbox = toolbox
  end

  def name
    @model_name
  end

  # In "Execuções da IA" and in the note of the team.
  def label
    "#{@record.name} · #{@tool_name}"
  end

  def description
    text = "#{@entry['description'].presence || @tool_name} (#{@record.name}: #{@record.description.to_s.squish})".first(MAX_DESCRIPTION)
    "#{text} #{Crm::AiTools::HttpTool::MODE_NOTES.fetch(@mode)}"
  end

  def parameters_schema
    schema = @entry['input_schema'].to_h.merge('type' => 'object')
    schema['properties'] ||= {}
    schema
  end

  def execute(**arguments)
    @toolbox.run(self, arguments)
  end

  def call(arguments)
    Crm::AiTools::McpCall.new(@record, @tool_name, arguments).perform
  end

  # What the team approves (CrmAiActionApproval): only the parameters of the saved schema.
  def approval_request(arguments)
    call = Crm::AiTools::McpCall.new(@record, @tool_name, arguments)
    { missing: call.missing, values: { mcp_tool_name: @tool_name, arguments: call.arguments } }
  end

  # What makes two calls the same, for the confirmation of an action.
  def confirmation_values(arguments)
    { tool: @tool_name, arguments: Crm::AiTools::McpCall.new(@record, @tool_name, arguments).arguments.sort.to_h }
  end
end
