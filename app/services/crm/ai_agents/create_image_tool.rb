# The image creation as the model sees it (Crm::AiAgents::MediaCreation decides what runs).
class Crm::AiAgents::CreateImageTool < RubyLLM::Tool
  description 'Create an image with AI and send it to the customer with your answer. Use it only when the customer asks for an ' \
              'image or clearly needs one. It is paid: one at a time. Never put personal data of the customer in the description.'
  parameter :description, description: 'What the image must show, in plain words (no names, phones, e-mails or documents)'
  parameter :shape, description: 'square, landscape or portrait (square when unsure)', required: false

  def self.tool_name
    'create_image'
  end

  def initialize(session:)
    super()
    @session = session
  end

  def name
    self.class.tool_name
  end

  def execute(description: nil, shape: nil)
    @session.create_image(description, shape)
  end
end
