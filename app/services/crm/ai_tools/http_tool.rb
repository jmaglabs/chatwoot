# One tool of another system (CrmAiTool) as the model sees it: its name, what it
# does (in the words of the administrator) and the parameters it fills. RubyLLM
# runs it during the provider call, because the model needs the answer to reply;
# the toolbox decides what may run and what goes back to the model.
class Crm::AiTools::HttpTool < RubyLLM::Tool
  MODE_NOTES = {
    'read' => 'It only looks things up.',
    'action' => 'It changes something in the other system: before calling it, tell the customer exactly what will be done ' \
                'and wait for a yes in a new message.'
  }.freeze

  attr_reader :record, :mode

  def initialize(record:, mode:, toolbox:)
    super()
    @record = record
    @mode = mode
    @toolbox = toolbox
  end

  def name
    @record.model_tool_name
  end

  def description
    "#{@record.description.to_s.strip} #{MODE_NOTES.fetch(@mode)}"
  end

  def parameters_schema
    properties = @record.parameters.to_h do |item|
      [item['name'], { 'type' => item['type'], 'description' => item['description'] }.compact]
    end
    { 'type' => 'object', 'properties' => properties, 'required' => @record.parameters.select { |item| item['required'] }.pluck('name'),
      'additionalProperties' => false }
  end

  def execute(**arguments)
    @toolbox.run(self, arguments)
  end

  # In "Execuções da IA" and in the note of the team.
  def label
    @record.name
  end

  def call(arguments)
    Crm::AiTools::HttpCall.new(@record, arguments).perform
  end

  # What the team approves (CrmAiActionApproval): only the declared parameters.
  def approval_request(arguments)
    request = Crm::AiTools::HttpRequest.new(@record, arguments)
    { missing: request.missing, values: { arguments: request.arguments } }
  end

  # What makes two calls the same, for the confirmation of an action.
  def confirmation_values(arguments)
    Crm::AiTools::HttpRequest.new(@record, arguments).arguments.sort.to_h
  end
end
